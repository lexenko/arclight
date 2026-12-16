import Foundation

public final class CodexChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?

    let executable: URL
    let model: String
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String
    private var sessionTokens: ChatTokens
    private let catalog: CodexModelCatalog.Snapshot
    private var process: Process?
    private let lock = NSLock()

    nonisolated(unsafe) static var noApprovalModeConfig = false

    public init(
        executable: URL, model: String = "", effort: ChatEffort = .medium, projectPath: String, serverCommand: String,
        session: String?, priorTokens: ChatTokens = ChatTokens(), catalog: CodexModelCatalog.Snapshot? = nil
    ) {
        self.executable = executable
        self.model = model
        self.effort = effort
        self.projectPath = projectPath
        self.serverCommand = serverCommand
        self.cliSession = session
        self.sessionTokens = priorTokens
        self.catalog = catalog ?? CodexModelCatalog.load()
    }

    public func close() {
        lock.lock()
        let p = process
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    static func tomlString(_ s: String) -> String {
        var out = "\""
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        out += "\""
        return out
    }

    public static func editorArguments(projectPath: String) -> [String] {
        ["mcp", "--project", projectPath, "--chat", "--native-image-gen"]
    }

    func arguments(resume: String?, images: [String] = [], approveMCP: Bool = true) -> [String] {
        let mcpArgs = Self.editorArguments(projectPath: projectPath).map(Self.tomlString)
            .joined(separator: ",")
        var a = ["exec", "--json", "--skip-git-repo-check"]
        a += EditorToolIsolation.codexArguments()
        a += [
            "-c", "sandbox_mode=\"read-only\"",
            "-c", "model_reasoning_effort=\(Self.tomlString(effort.rawValue))",
            "-c", "mcp_servers.arclight.command=\(Self.tomlString(serverCommand))",
            "-c", "mcp_servers.arclight.args=[\(mcpArgs)]",
            "-c", "mcp_servers.arclight.enabled=true",
            "-c", "mcp_servers.arclight.required=true",
        ]
        if approveMCP {
            a += ["-c", "mcp_servers.arclight.default_tools_approval_mode=\"approve\""]
        }
        if !model.isEmpty {
            a += ["--model", model]
        }
        let imageArgs = images.flatMap { ["--image", $0] }
        if let resume {
            a += ["resume"] + imageArgs + [resume, "-"]
        } else {
            a += imageArgs + ["-"]
        }
        return a
    }

    static func promptText(
        _ text: String, attachments: [ChatAttachment], context: String?, systemPrompt: String?
    ) -> (prompt: String, images: [String]) {
        var parts: [String] = []
        if let systemPrompt, !systemPrompt.isEmpty {
            parts.append("<arclight_instructions>\n\(systemPrompt)\n</arclight_instructions>")
        }
        if let context, !context.isEmpty {
            parts.append(context)
        }
        var images: [String] = []
        var notes: [String] = []
        for a in attachments {
            var note = "- \(a.name): \(a.path)"
            switch a.kind {
            case .image:
                if FileManager.default.isReadableFile(atPath: a.path) {
                    images.append(a.path)
                } else {
                    note += " (couldn't be read as an image)"
                }
            case .text:
                if let d = try? Data(contentsOf: URL(fileURLWithPath: a.path)) {
                    var s = String(decoding: d, as: UTF8.self)
                    if s.count > ChatAttachment.maxTextChars {
                        s = String(s.prefix(ChatAttachment.maxTextChars)) + "\n… (cut here)"
                    }
                    parts.append("<file name=\"\(a.name)\">\n\(s)\n</file>")
                }
            case .pdf:
                parts.append("[Attached PDF file at \(a.path)]")
            case .file:
                note += " (not readable in the chat; import it to use it)"
            }
            notes.append(note)
        }
        if !notes.isEmpty {
            let header =
                "The user attached \(attachments.count == 1 ? "this file" : "these files"). Copies are kept on this Mac; "
                + "asset_import {\"path\": …} brings one into the project:"
            parts.append(([header] + notes).joined(separator: "\n"))
        }
        if !text.isEmpty || parts.isEmpty {
            parts.append(text)
        }
        return (parts.joined(separator: "\n\n"), images)
    }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let codexCapability = """
            Codex image generation:
            - You have Codex's built-in `image_gen` tool included in the user's Codex subscription (supports reference images and transparent backgrounds).
            - For illustrations, plates, textures, sprites, and look exploration on Codex, ALWAYS prefer your native `image_gen` tool (then save into the project with `asset_import` path when available, avoiding inline base64) instead of Arclight's paid `fal.ai` `image_generate`.
            - Never invoke paid `fal.ai` tools without explicitly asking the user first and receiving native approval.
            """
        let instructions =
            ChatPrompt.workflowSummary + "\n" + codexCapability + "\n" + EditorToolIsolation.codexInstructions
        let sys =
            cliSession == nil
            ? ChatPrompt.system(instructions: instructions, projectPath: projectPath)
            : nil
        let (prompt, images) = Self.promptText(text, attachments: attachments, context: context, systemPrompt: sys)
        let input = Data(prompt.utf8)
        do {
            try await turn(input, images: images, approveMCP: !Self.noApprovalModeConfig, onEvent: onEvent)
        } catch is UnsupportedApprovalConfig {
            Self.noApprovalModeConfig = true
            try await turn(input, images: images, approveMCP: false, onEvent: onEvent)
        }
    }

    private struct UnsupportedApprovalConfig: Error {}

    private func turn(
        _ message: Data, images: [String], approveMCP: Bool, onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let existingSession = cliSession
        let p = Process()
        p.executableURL = executable
        p.arguments = arguments(resume: cliSession, images: images, approveMCP: approveMCP)
        p.currentDirectoryURL = URL(fileURLWithPath: projectPath)
        var env = ProcessInfo.processInfo.environment
        let binDir = executable.deletingLastPathComponent().path
        env["PATH"] =
            binDir.isEmpty ? CLILocator.searchPath(env["PATH"]) : "\(binDir):\(CLILocator.searchPath(env["PATH"]))"
        p.environment = env
        let input = Pipe(), output = Pipe(), errors = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = errors
        let exitWaiter = ProcessExitWaiter(p)
        lock.withLock { process = p }
        signal(SIGPIPE, SIG_IGN)
        try p.run()
        try? input.fileHandleForWriting.write(contentsOf: message)
        try? input.fileHandleForWriting.close()

        let stderr = LockedText()
        errors.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { stderr.append(d) }
        }
        let effectiveModel = model.isEmpty ? catalog.current : model
        let ctx = effectiveModel.flatMap { CodexModelCatalog.contextWindow(for: $0, in: catalog) }
        var parser = CodexStreamParser(
            model: effectiveModel, contextWindow: ctx, priorSessionTokens: sessionTokens)
        try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                for e in parser.feed(Data(line.utf8)) { onEvent(e) }
            }
        } onCancel: { [weak p] in
            p?.terminate()
        }
        await exitWaiter.wait()
        lock.withLock { process = nil }
        errors.fileHandleForReading.readabilityHandler = nil
        let rest = errors.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty { stderr.append(rest) }
        if !parser.lastSessionTokens.isEmpty { sessionTokens = parser.lastSessionTokens }
        if let s = parser.sessionId { cliSession = s }
        if Task.isCancelled {
            if existingSession == nil { cliSession = nil }
            throw CancellationError()
        }
        if let e = parser.error {
            if existingSession == nil { cliSession = nil }
            throw ChatAPIError.stream(e)
        }
        if p.terminationStatus != 0 {
            let err = stderr.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if existingSession == nil { cliSession = nil }
            if approveMCP, !parser.started, err.contains("default_tools_approval_mode") {
                throw UnsupportedApprovalConfig()
            }
            throw ChatAPIError.stream(
                err.isEmpty ? "Codex CLI exited with status \(p.terminationStatus)" : String(err.suffix(500)))
        }
    }
}
