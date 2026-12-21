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
        try await send(text, attachments: attachments, context: context, reviewBrief: nil, onEvent: onEvent)
    }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?, reviewBrief: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let codexCapability = """
            Codex image generation:
            - You have Codex's built-in `image_gen` tool included in the user's Codex subscription (supports reference images and transparent backgrounds).
            - For complex new illustration use `image_gen` at the first draft. Import its saved path with `asset_import`. Preserve the user’s chosen source, media and generation restrictions.
            - Never invoke paid `fal.ai` tools without explicitly asking the user first and receiving native approval.
            """
        let instructions =
            ChatPrompt.workflowSummary + "\n" + codexCapability + "\n" + EditorToolIsolation.codexInstructions
        let sys =
            cliSession == nil
            ? ChatPrompt.system(instructions: instructions, projectPath: projectPath)
            : nil
        let (prompt, images) = Self.promptText(text, attachments: attachments, context: context, systemPrompt: sys)
        var delivery = Delivery(reviewingEnabled: reviewBrief != nil)
        try await author(prompt, images: images, delivery: &delivery, onEvent: onEvent)
        guard let brief = reviewBrief else { return }
        // A single revision, then a second reading. Never let a critic approve a user decision.
        for pass in 0...1 {
            try Task.checkCancellation()
            guard let card = delivery.card else { return }
            guard let review = VisualReview(card, brief: brief, firstPass: pass == 0) else {
                onEvent(.choice(card))
                return
            }
            guard cliSession != nil else {
                onEvent(.notice("Independent review needs an active session. Ask to retry the review."))
                return
            }
            let id = UUID().uuidString
            onEvent(.toolStart(id: id, name: "visual_review", input: card.stage.label))
            let revision: VisualReview.Revision?
            do {
                revision = try await inspect(review, delivery: &delivery, onEvent: onEvent)
            } catch {
                try Task.checkCancellation()
                onEvent(.toolEnd(id: id, ok: false, summary: "Independent visual review unavailable.", image: nil))
                if case VisualReview.Failure.stale = error {
                    onEvent(
                        .notice("The draft changed during review. Ask for a new preview to review the latest version."))
                    return
                }
                onEvent(.notice("Independent review could not finish. The draft is saved. Ask to retry the review."))
                return
            }
            try Task.checkCancellation()
            guard let revision else {
                onEvent(.toolEnd(id: id, ok: true, summary: "No redraw requested.", image: nil))
                onEvent(.choice(card))
                return
            }
            guard pass == 0 else {
                onEvent(.toolEnd(id: id, ok: false, summary: revision.feedback, image: nil))
                onEvent(
                    .notice(
                        "The revised draft did not pass art review. It is saved for another pass. "
                            + "Ask to revise it to continue.\n" + revision.feedback
                    ))
                return
            }
            onEvent(
                .toolEnd(
                    id: id, ok: true, summary: "Returned to the artist for revision.\n" + revision.feedback, image: nil)
            )
            delivery.card = nil
            try await author(revision.prompt, images: [], delivery: &delivery, onEvent: onEvent)
            guard let replacement = delivery.card, replacement.stage == card.stage,
                VisualReview(replacement, brief: brief) != nil
            else {
                onEvent(.notice("The revision ended without a reviewable replacement for this stage."))
                return
            }
        }
    }

    private struct Delivery {
        let reviewingEnabled: Bool
        var card: ChatChoice?
        var usage = ChatUsage(scope: .turn)
        var reviewerText = ""
        mutating func receive(_ event: ChatEvent, reviewing: Bool, emit: (ChatEvent) -> Void) {
            guard reviewingEnabled else { emit(event); return }
            switch event {
            case .choice(let c) where !reviewing: card = c
            case .text(let s) where reviewing: reviewerText += s
            case .usage(let u):
                usage.tokens += u.tokens
                if !reviewing {
                    usage.authorTokens = (usage.authorTokens ?? ChatTokens()) + u.tokens
                    usage.model = u.model
                    usage.contextWindow = u.contextWindow
                }
                if let t = u.modelTime { usage.modelTime = (usage.modelTime ?? 0) + t }
                emit(.usage(usage))
            default: if !reviewing { emit(event) }
            }
        }
    }

    private func author(
        _ prompt: String, images: [String], delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let input = Data(prompt.utf8)
        do {
            try await turn(
                input, images: images, approveMCP: !Self.noApprovalModeConfig, delivery: &delivery, onEvent: onEvent)
        } catch is UnsupportedApprovalConfig {
            Self.noApprovalModeConfig = true
            try await turn(input, images: images, approveMCP: false, delivery: &delivery, onEvent: onEvent)
        }
    }

    private func inspect(
        _ review: VisualReview, delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> VisualReview.Revision? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("art-review-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = URL(fileURLWithPath: projectPath)
        let revisions = try review.render(project: project, directory: dir)
        try JSONEncoder().encode(review.schema).write(to: dir.appendingPathComponent("response.json"))
        let images = review.frames.indices.map { dir.appendingPathComponent("\($0).jpg").path }
        delivery.reviewerText = ""
        try await turn(
            Data(review.prompt.utf8), images: images, approveMCP: false, directory: dir,
            delivery: &delivery, onEvent: onEvent)
        let store = try ProjectStore(url: project)
        for (id, rev) in revisions where try store.scene(id).rev != rev { throw VisualReview.Failure.stale }
        let lastMessage = try? String(contentsOf: dir.appendingPathComponent("result.json"), encoding: .utf8)
        return try review.revision(lastMessage ?? delivery.reviewerText)
    }

    func reviewArguments(images: [String]) -> [String] {
        var args = [
            "exec", "--json", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
            "--sandbox", "read-only", "--output-schema", "response.json", "--output-last-message", "result.json",
        ]
        for feature in EditorToolIsolation.codexDisabledFeatures + ["image_generation"] {
            args += ["--disable", feature]
        }
        for override in EditorToolIsolation.codexConfigOverrides { args += ["-c", override] }
        args += ["-c", "model_reasoning_effort=\"medium\""]
        if !model.isEmpty { args += ["--model", model] }
        return args + images.flatMap { ["--image", $0] } + ["-"]
    }

    private struct UnsupportedApprovalConfig: Error {}

    private func turn(
        _ message: Data, images: [String], approveMCP: Bool, directory: URL? = nil,
        delivery: inout Delivery, onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        try Task.checkCancellation()
        let reviewing = directory != nil
        let existingSession = cliSession
        let p = Process()
        p.executableURL = executable
        p.arguments =
            reviewing
            ? reviewArguments(images: images) : arguments(resume: cliSession, images: images, approveMCP: approveMCP)
        p.currentDirectoryURL = directory ?? URL(fileURLWithPath: projectPath)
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
        defer { lock.withLock { process = nil } }
        try p.run()
        let timeout: Task<Void, Never>? =
            reviewing
            ? Task {
                do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
                if p.isRunning { p.terminate() }
            } : nil
        defer { timeout?.cancel() }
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
            model: effectiveModel, contextWindow: ctx, priorSessionTokens: reviewing ? ChatTokens() : sessionTokens)
        try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                for e in parser.feed(Data(line.utf8)) { delivery.receive(e, reviewing: reviewing, emit: onEvent) }
            }
        } onCancel: { [weak p] in
            p?.terminate()
        }
        await exitWaiter.wait()
        errors.fileHandleForReading.readabilityHandler = nil
        let rest = errors.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty { stderr.append(rest) }
        if !reviewing {
            if !parser.lastSessionTokens.isEmpty { sessionTokens = parser.lastSessionTokens }
            if let s = parser.sessionId { cliSession = s }
        }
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
