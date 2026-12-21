import Foundation
import Testing

@testable import ArclightCore

private final class TrimStream: MessageStreaming, @unchecked Sendable {
    var bodies: [JSONValue] = []
    func stream(
        _ body: JSONValue, beta: [String], onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> StreamedMessage {
        bodies.append(body)
        var m = StreamedMessage()
        m.content = [["type": "text", "text": "ok"]]
        m.stopReason = "end_turn"
        return m
    }
}

private final class TrimTools: ChatToolRunner, @unchecked Sendable {
    var tools: [MCPToolInfo] = []
    var instructions = ""
    func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> (content: [JSONValue], isError: Bool) {
        ([], false)
    }
}

@Suite struct APIChatHistoryTrimTests {
    private func image(_ data: String) -> JSONValue {
        ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": .string(data)]]
    }

    private func toolResult(_ id: String, _ blocks: [JSONValue]) -> JSONValue {
        ["type": "tool_result", "tool_use_id": .string(id), "content": .array(blocks)]
    }

    private func round(_ n: Int) -> [JSONValue] {
        [
            [
                "role": "assistant",
                "content": .array([
                    ["type": "tool_use", "id": .string("t\(n)"), "name": "render_frames", "input": [:]]
                ]),
            ],
            [
                "role": "user",
                "content": .array([toolResult("t\(n)", [["type": "text", "text": "rendered"], image("img\(n)")])]),
            ],
        ]
    }

    private func attachmentMessage() -> JSONValue {
        ["role": "user", "content": .array([image("user-attach"), ["type": "text", "text": "use this"]])]
    }

    private func images(in m: JSONValue) -> [String] {
        (m["content"]?.array ?? []).flatMap { block -> [String] in
            if block["type"]?.string == "image" {
                return [block["source"]?["data"]?.string ?? ""]
            }
            if block["type"]?.string == "tool_result" {
                return (block["content"]?.array ?? []).compactMap { b -> String? in
                    b["type"]?.string == "image" ? b["source"]?["data"]?.string ?? "" : nil
                }
            }
            return []
        }
    }

    @Test func keepsTheRecentTwoRoundsAndUserAttachments() {
        var history = [attachmentMessage()]
        for n in 1...4 { history += round(n) }
        let trimmed = APIChatBackend.trimOldToolImages(history)

        #expect(images(in: trimmed[0]) == ["user-attach"])
        #expect(images(in: trimmed[2]).isEmpty)
        #expect(images(in: trimmed[4]).isEmpty)
        #expect(images(in: trimmed[6]) == ["img3"])
        #expect(images(in: trimmed[8]) == ["img4"])
        let oldResult = trimmed[2]["content"]?.array?.first
        #expect(oldResult?["content"]?.array?.first?["text"]?.string == "rendered")
        #expect(oldResult?["content"]?.array?.last?["type"]?.string == "text")
        #expect(oldResult?["content"]?.array?.last?["text"]?.string?.contains("trimmed") == true)
        #expect(trimmed[1] == history[1])
        #expect(images(in: history[2]) == ["img1"])
    }

    @Test func nonVisualToolsDoNotDisplacePreviewsInTheRequest() async throws {
        let edit: [JSONValue] = [
            [
                "role": "assistant",
                "content": [["type": "tool_use", "id": "edit", "name": "scene_create", "input": [:]]],
            ],
            ["role": "user", "content": .array([toolResult("edit", [["type": "text", "text": "saved"]])])],
        ]
        let history = round(1) + round(2) + edit + round(3)
        let stream = TrimStream()
        let backend = APIChatBackend(
            client: stream, runner: TrimTools(), model: .opus, effort: .medium, projectPath: "/p.arclight",
            history: history)
        try await backend.send("compare", context: nil, onEvent: { _ in })
        let sent = try #require(stream.bodies.first?["messages"]?.array)
        #expect(sent.flatMap { images(in: $0) } == ["img2", "img3"])
        #expect(sent[5] == edit[1])
        #expect(ChatTranscript.compactHistory(sent) == sent)
    }

    @Test func keepCountIsConfigurableAndTextOnlyHistoryIsUntouched() {
        var history = [attachmentMessage()]
        for n in 1...3 { history += round(n) }
        let one = APIChatBackend.trimOldToolImages(history, keepingRecentRounds: 1)
        #expect(images(in: one[2]).isEmpty)
        #expect(images(in: one[4]).isEmpty)
        #expect(images(in: one[6]) == ["img3"])

        let textOnly: [JSONValue] = [
            ["role": "user", "content": .array([["type": "text", "text": "hi"]])],
            ["role": "assistant", "content": .array([["type": "text", "text": "hello"]])],
        ]
        #expect(APIChatBackend.trimOldToolImages(textOnly) == textOnly)
    }

    @Test func stringResultsAndAssistantMessagesAreNeverRewritten() {
        var history: [JSONValue] = [
            [
                "role": "assistant",
                "content": .array([image("assistant-side"), ["type": "text", "text": "x"]]),
            ],
            [
                "role": "user",
                "content": .array([
                    ["type": "tool_result", "tool_use_id": "t1", "content": "plain error", "is_error": true]
                ]),
            ],
            ["role": "user", "content": .array([["type": "text", "text": "older plain user"]])],
        ]
        for n in 2...3 { history += round(n) }
        #expect(APIChatBackend.trimOldToolImages(history) == history)
    }

    @Test func requestsTrimOldImagesWhileStoredHistoryKeepsThem() async throws {
        var history = [attachmentMessage()]
        for n in 1...3 { history += round(n) }
        let stream = TrimStream()
        let b = APIChatBackend(
            client: stream, runner: TrimTools(), model: .opus, effort: .medium, projectPath: "/p.arclight",
            history: history)
        try await b.send("next", context: nil, onEvent: { _ in })

        let sent = try #require(stream.bodies.first?["messages"]?.array)
        #expect(images(in: sent[0]) == ["user-attach"])
        #expect(images(in: sent[2]).isEmpty)
        #expect(images(in: sent[4]) == ["img2"])
        #expect(images(in: sent[6]) == ["img3"])
        #expect(images(in: b.history[2]) == ["img1"])
        #expect(b.history.count == 8)
        #expect(b.history[6]["content"]?.array?.last?["text"]?.string == "next")
    }
}
