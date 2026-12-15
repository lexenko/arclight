import Foundation

public final class CLIChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?

    let executable: URL
    let model: ChatModel
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String
    private var process: Process?
    private let lock = NSLock()

    nonisolated(unsafe) static var noThinkingDisplay = false

    public init(
        executable: URL, model: ChatModel, effort: ChatEffort = .medium, projectPath: String, serverCommand: String,
        session: String?
    ) {
        self.executable = executable
        self.model = model
        self.effort = effort
        self.projectPath = projectPath
        self.serverCommand = serverCommand
        self.cliSession = session
    }

    public func close() {
        lock.lock()
        let p = process
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    func arguments(resume: String?, newSession: String, thinkingDisplay: Bool = true) -> [String] {
        let mcp: JSONValue = [
            "mcpServers": [
                "arclight": [
                    "command": .string(serverCommand), "args": ["mcp", "--project", .string(projectPath), "--chat"],
                ]
            ]
        ]
        var a = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--model", model.rawValue, "--effort", effort.rawValue,
            "--strict-mcp-config", "--mcp-config", ChatPrompt.compact(mcp),
            "--tools", "",
            "--allowedTools", "mcp__arclight__*",
            "--append-system-prompt", ChatPrompt.system(instructions: "", projectPath: projectPath),
        ]
        if thinkingDisplay { a += ["--thinking-display", "summarized"] }
        if let resume { a += ["--resume", resume] } else { a += ["--session-id", newSession] }
        return a
    }

    static func inputLine(_ text: String, attachments: [ChatAttachment], context: String?) -> Data {
        var blocks: [JSONValue] = []
        if let context, !context.isEmpty { blocks.append(["type": "text", "text": .string(context)]) }
        blocks += ChatAttachment.contentBlocks(attachments)
        if !text.isEmpty || blocks.isEmpty { blocks.append(["type": "text", "text": .string(text)]) }
        let line: JSONValue = ["type": "user", "message": ["role": "user", "content": .array(blocks)]]
        return Data((ChatPrompt.compact(line) + "\n").utf8)
    }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let input = Self.inputLine(text, attachments: attachments, context: context)
        do {
            try await turn(input, thinkingDisplay: !Self.noThinkingDisplay, onEvent: onEvent)
        } catch is Unsupported {
            Self.noThinkingDisplay = true
            try await turn(input, thinkingDisplay: false, onEvent: onEvent)
        }
    }

    private struct Unsupported: Error {}

    private func turn(
        _ message: Data, thinkingDisplay: Bool, onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let session = cliSession ?? UUID().uuidString.lowercased()
        let p = Process()
        p.executableURL = executable
        p.arguments = arguments(resume: cliSession, newSession: session, thinkingDisplay: thinkingDisplay)
        p.currentDirectoryURL = URL(fileURLWithPath: projectPath)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = CLILocator.searchPath(env["PATH"])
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
        var parser = CLIStreamParser()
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
        if let s = parser.sessionId { cliSession = s }
        if Task.isCancelled { throw CancellationError() }
        if let e = parser.error { throw ChatAPIError.stream(e) }
        if p.terminationStatus != 0 {
            let err = stderr.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if thinkingDisplay, !parser.started, err.contains("thinking-display") { throw Unsupported() }
            throw ChatAPIError.stream(
                err.isEmpty
                    ? "the command-line agent exited with status \(p.terminationStatus)" : String(err.suffix(500)))
        }
        if cliSession == nil { cliSession = session }
    }
}

final class LockedText: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}

final class ProcessExitWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var exited = false
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ process: Process) {
        process.terminationHandler = { [weak self] _ in
            self?.signal()
        }
    }

    private func signal() {
        lock.lock()
        guard !exited else {
            lock.unlock()
            return
        }
        exited = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume()
    }

    func wait() async {
        await withCheckedContinuation { cont in
            lock.lock()
            if exited {
                lock.unlock()
                cont.resume()
            } else {
                continuation = cont
                lock.unlock()
            }
        }
    }
}
