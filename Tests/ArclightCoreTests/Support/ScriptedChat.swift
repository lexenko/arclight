import Foundation
import Testing

@testable import ArclightCore

/// One backend owns each script. Configure before sending and inspect the
/// recorded calls after the task completes. Cancellation happens inside the
/// current call so tests never race a running task to install a callback.
final class ScriptedChatStream: MessageStreaming, @unchecked Sendable {
    private var replies: [Result<StreamedMessage, ChatAPIError>]
    private(set) var bodies: [JSONValue] = []
    private(set) var betas: [[String]] = []
    init(_ replies: [Result<StreamedMessage, ChatAPIError>]) { self.replies = replies }

    func stream(
        _ body: JSONValue, beta: [String], onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws
        -> StreamedMessage
    {
        bodies.append(body)
        betas.append(beta)
        let r = try #require(replies.first, "Unexpected extra API round")
        replies.removeFirst()
        if case .success(let m) = r {
            for b in m.content where b["type"]?.string == "text" { onEvent(.text(b["text"]?.string ?? "")) }
        }
        return try r.get()
    }
}

final class ScriptedChatTools: ChatToolRunner, @unchecked Sendable {
    var tools = [
        MCPToolInfo(name: "scene_get", description: "read", inputSchema: ["type": "object"]),
        MCPToolInfo(name: "render_frames", description: "render", inputSchema: ["properties": [:]]),
    ]
    var instructions = "SERVER NOTES"
    private(set) var calls: [(String, [String: JSONValue])] = []
    var rejectNextPreview = false
    var cancelOnCall = false
    func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> (content: [JSONValue], isError: Bool) {
        calls.append((name, arguments))
        if cancelOnCall { withUnsafeCurrentTask { $0?.cancel() } }
        if name == ChatChoice.toolName, rejectNextPreview {
            rejectNextPreview = false
            return ([["type": "text", "text": "Missing artwork"]], true)
        }
        if name == "render_frames" {
            return (
                [["type": "text", "text": "rendered"], ["type": "image", "data": "AAEC", "mimeType": "image/jpeg"]],
                false
            )
        }
        return ([["type": "text", "text": "scene a"]], false)
    }
}

func chatReply(_ content: [JSONValue], stop: String, invalid: Set<String> = []) -> StreamedMessage {
    var m = StreamedMessage()
    m.content = content
    m.stopReason = stop
    m.invalidToolInputs = invalid
    return m
}

func chatCall(_ id: String, _ name: String, _ input: JSONValue = [:]) -> JSONValue {
    ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input]
}

func scriptedBackend(
    _ stream: ScriptedChatStream, _ tools: ScriptedChatTools, model: ChatModel = .opus, web: Bool = false
) -> APIChatBackend {
    let b = APIChatBackend(
        client: stream, runner: tools, model: model, effort: .medium, projectPath: "/p.arclight", history: [], web: web)
    b.retryDelays = [0, 0]
    return b
}
