import Foundation
import os

public final class CLIChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?

    let executable: URL
    let model: ChatModel
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String
    private let process = ChatProcess()

    private static let noThinkingDisplay = OSAllocatedUnfairLock(initialState: false)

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

    public func close() { process.close() }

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
            try await turn(input, thinkingDisplay: Self.noThinkingDisplay.withLock { !$0 }, onEvent: onEvent)
        } catch is Unsupported {
            Self.noThinkingDisplay.withLock { $0 = true }
            try await turn(input, thinkingDisplay: false, onEvent: onEvent)
        }
    }

    private struct Unsupported: Error {}

    private func turn(
        _ message: Data, thinkingDisplay: Bool, onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let session = cliSession ?? UUID().uuidString.lowercased()
        let args = arguments(resume: cliSession, newSession: session, thinkingDisplay: thinkingDisplay)
        var parser = CLIStreamParser()
        let exit = try await process.run(
            executable: executable, arguments: args, directory: URL(fileURLWithPath: projectPath),
            environment: CLILocator.environment(), input: message
        ) { line in
            for event in parser.feed(line) { onEvent(event) }
        }
        if let s = parser.sessionId { cliSession = s }
        try Task.checkCancellation()
        if let e = parser.error { throw ChatAPIError.stream(e) }
        if exit.status != 0 {
            if thinkingDisplay, !parser.started, exit.error.contains("thinking-display") { throw Unsupported() }
            throw exit.failure("the command-line agent")
        }
        if cliSession == nil { cliSession = session }
    }
}
