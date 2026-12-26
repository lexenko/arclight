import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatEngineTests {
    @Test func toolLoopSendsAllResultsInOneMessageAndConvertsImages() async throws {
        let s = ScriptedChatStream([
            .success(
                chatReply(
                    [
                        ["type": "thinking", "thinking": "plan", "signature": "sig"], chatCall("t1", "scene_get"),
                        chatCall("t2", "render_frames", ["scale": 0.25]),
                    ], stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "Done."]], stop: "end_turn")),
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(s, tools)
        let ev = ChatEventRecorder()
        try await b.send("make it red", context: "<editor>x</editor>", onEvent: { ev.add($0) })

        #expect(tools.calls.map(\.0) == ["scene_get", "render_frames"])
        #expect(b.history.count == 4)
        let results = try #require(b.history[2]["content"]?.array)
        #expect(results.count == 2)
        #expect(results.allSatisfy { $0["type"]?.string == "tool_result" })
        let img = try #require(results[1]["content"]?.array?.last)
        #expect(img["type"]?.string == "image")
        #expect(img["source"]?["media_type"]?.string == "image/jpeg")
        #expect(b.history[1]["content"]?.array?.first?["signature"]?.string == "sig")
        #expect(
            b.history[0]["content"]?.array?.map { $0["text"]?.string ?? "" } == ["<editor>x</editor>", "make it red"])
        #expect(ev.events.contains(.toolEnd(id: "t2", ok: true, summary: "rendered", image: Data([0, 1, 2]))))
        #expect(ev.events.last == .text("Done."))
    }

    @Test func historyIsAppendOnlyAcrossTurns() async throws {
        let s = ScriptedChatStream([
            .success(chatReply([chatCall("t1", "scene_get")], stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "a"]], stop: "end_turn")),
            .success(chatReply([["type": "text", "text": "b"]], stop: "end_turn")),
        ])
        let b = scriptedBackend(s, ScriptedChatTools())
        try await b.send("one", context: nil, onEvent: { _ in })
        let first = b.history
        try await b.send("two", context: nil, onEvent: { _ in })
        #expect(Array(b.history.prefix(first.count)) == first)
        let m1 = try #require(s.bodies[1]["messages"]?.array), m2 = try #require(s.bodies[2]["messages"]?.array)
        #expect(Array(m2.prefix(m1.count)) == m1)
    }

    @Test func attachmentsGoBeforeTheTextAndAloneNeedNoText() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try ChatAttachment.store(data: Data("%PDF-1.4".utf8), name: "brief.pdf", project: dir)
        let s = ScriptedChatStream([
            .success(chatReply([["type": "text", "text": "a"]], stop: "end_turn")),
            .success(chatReply([["type": "text", "text": "b"]], stop: "end_turn")),
        ])
        let b = scriptedBackend(s, ScriptedChatTools())
        try await b.send("use this", attachments: [a], context: "<editor>x</editor>", onEvent: { _ in })
        let first = try #require(s.bodies[0]["messages"]?.array?.last?["content"]?.array)
        #expect(first.map { $0["type"]?.string } == ["text", "document", "text", "text"])
        #expect(first.last?["text"]?.string == "use this")
        try await b.send("", attachments: [a], context: nil, onEvent: { _ in })
        let second = try #require(s.bodies[1]["messages"]?.array?.last?["content"]?.array)
        #expect(second.map { $0["type"]?.string } == ["document", "text"])
    }

    @Test func invalidToolInputIsAnErrorResultAndNotRun() async throws {
        let s = ScriptedChatStream([
            .success(chatReply([chatCall("t1", "scene_get")], stop: "tool_use", invalid: ["t1"])),
            .success(chatReply([["type": "text", "text": "ok"]], stop: "end_turn")),
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(s, tools)
        try await b.send("x", context: nil, onEvent: { _ in })
        #expect(tools.calls.isEmpty)
        #expect(b.history[2]["content"]?.array?.first?["is_error"]?.bool == true)
    }

    @Test func requestBodyIsCacheFriendlyAndUsesCurrentAPIShape() async throws {
        let s = ScriptedChatStream([.success(chatReply([["type": "text", "text": "hi"]], stop: "end_turn"))])
        try await scriptedBackend(s, ScriptedChatTools()).send("x", context: nil, onEvent: { _ in })
        let body = try #require(s.bodies.first)
        #expect(body["model"]?.string == "claude-opus-5-5")
        #expect(body["stream"]?.bool == true)
        #expect(body["thinking"]?["type"]?.string == "adaptive")
        #expect(body["output_config"]?["effort"]?.string == "medium")
        #expect(body["cache_control"]?["type"]?.string == "ephemeral")
        #expect(body["fallbacks"]?.string == "default")
        #expect(s.betas.first == ["server-side-fallback-2026-07-01"])
        let tools = try #require(body["tools"]?.array)
        #expect(tools.map { $0["name"]?.string ?? "" } == ["render_frames", "scene_get", "ask_choice", "update_plan"])
        #expect(tools.allSatisfy { $0["eager_input_streaming"]?.bool == true })
        #expect(tools.allSatisfy { $0["input_schema"]?["type"]?.string == "object" })
        #expect(body["system"]?.array?.first?["text"]?.string?.contains("SERVER NOTES") == true)
    }

    @Test func haikuHasNoFallback() async throws {
        let s = ScriptedChatStream([.success(chatReply([["type": "text", "text": "hi"]], stop: "end_turn"))])
        try await scriptedBackend(s, ScriptedChatTools(), model: .haiku).send("x", context: nil, onEvent: { _ in })
        #expect(s.bodies.first?["fallbacks"] == nil)
        #expect(s.betas.first == [])
    }

    @Test func busyServiceIsRetriedAndBadKeyIsNot() async throws {
        let s = ScriptedChatStream([
            .failure(.http(529, "overloaded")),
            .success(chatReply([["type": "text", "text": "hi"]], stop: "end_turn")),
        ])
        let ev = ChatEventRecorder()
        try await scriptedBackend(s, ScriptedChatTools()).send("x", context: nil, onEvent: { ev.add($0) })
        #expect(s.bodies.count == 2)
        #expect(ev.events.contains(.notice("The AI service is busy — trying again…")))

        let bad = ScriptedChatStream([.failure(.badKey("invalid x-api-key"))])
        let b = scriptedBackend(bad, ScriptedChatTools())
        await #expect(throws: ChatAPIError.self) { try await b.send("x", context: nil, onEvent: { _ in }) }
        #expect(bad.bodies.count == 1)
    }

    @Test func aFailedTurnIsMergedIntoTheNextUserMessage() async throws {
        let s = ScriptedChatStream([
            .failure(.badKey("nope")), .success(chatReply([["type": "text", "text": "hi"]], stop: "end_turn")),
        ])
        let b = scriptedBackend(s, ScriptedChatTools())
        _ = try? await b.send("first", context: nil, onEvent: { _ in })
        try await b.send("second", context: nil, onEvent: { _ in })
        #expect(b.history.count == 2)
        #expect(b.history[0]["content"]?.array?.count == 2)
    }

    @Test func refusalIsReportedAndToolsDontRun() async throws {
        var m = chatReply([chatCall("t1", "scene_get")], stop: "refusal")
        m.stopDetails = ["type": "refusal", "category": "cyber"]
        let tools = ScriptedChatTools()
        let ev = ChatEventRecorder()
        let b = scriptedBackend(ScriptedChatStream([.success(m)]), tools)
        try await b.send("x", context: nil, onEvent: { ev.add($0) })
        #expect(tools.calls.isEmpty)
        #expect(ev.events.contains(.notice("The model declined this request (cyber).")))
        #expect(b.history.last?["content"]?.array?.first?["is_error"]?.bool == true)
    }

    @Test func stoppingDuringToolsAnswersEveryCall() async throws {
        let s = ScriptedChatStream([
            .success(chatReply([chatCall("t1", "scene_get"), chatCall("t2", "scene_get")], stop: "tool_use"))
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(s, tools)
        tools.cancelOnCall = true
        let task = Task { try await b.send("x", context: nil, onEvent: { _ in }) }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(tools.calls.count == 1)
        let results = try #require(b.history.last?["content"]?.array)
        #expect(results.count == 2)
        #expect(results[1]["is_error"]?.bool == true)
    }
}

@Suite struct ChatWebSearchTests {
    @Test func searchBlocksStreamAsToolRowsAndAreKeptVerbatim() throws {
        var a = MessageAssembler()
        let events: [String] = [
            #"{"type":"content_block_start","index":0,"content_block":{"type":"server_tool_use","id":"srv1","name":"web_search"}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"query\":\"free cc0 3d plant pot\"}"}}"#,
            #"{"type":"content_block_stop","index":0}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"web_search_tool_result","tool_use_id":"srv1","content":[{"type":"web_search_result","url":"https://polyhaven.com/a/potted_plant_01","title":"Potted Plant 01","encrypted_content":"abc"}]}}"#,
            #"{"type":"content_block_stop","index":1}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
            #"{"type":"message_stop"}"#,
        ]
        var out: [ChatEvent] = []
        for e in events { if let ev = try a.feed(Data(e.utf8)) { out.append(ev) } }
        #expect(out.count == 2)
        guard case .toolStart(let id, let name, let input) = out[0],
            case .toolEnd(let id2, let ok, let summary, _) = out[1]
        else { Issue.record("expected a tool row"); return }
        #expect(id == "srv1" && id2 == "srv1" && name == "web_search" && input.contains("plant pot") && ok)
        #expect(summary.contains("Potted Plant 01 — https://polyhaven.com/a/potted_plant_01"))
        #expect(a.message.content[0]["input"]?["query"] == "free cc0 3d plant pot")
        #expect(a.message.content[1]["content"]?.array?.first?["encrypted_content"] == "abc")
        let err = MessageAssembler.serverResult(
            id: "x", block: ["type": "web_search_tool_result", "content": ["error_code": "max_uses_exceeded"]])
        #expect(err == .toolEnd(id: "x", ok: false, summary: "failed: max_uses_exceeded", image: nil))
    }

    @Test func pausedSearchTurnContinuesAndOrgWithoutSearchFallsBack() async throws {
        let paused: JSONValue = [
            "type": "server_tool_use", "id": "srv1", "name": "web_search", "input": ["query": "x"],
        ]
        let s = ScriptedChatStream([
            .failure(.http(400, "web search is not enabled for this organization")),
            .success(chatReply([paused], stop: "pause_turn")),
            .success(chatReply([["type": "text", "text": "Found it."]], stop: "end_turn")),
        ])
        let b = scriptedBackend(s, ScriptedChatTools(), web: true)
        let recorder = ChatEventRecorder()
        try await b.send("find a free pot model", context: nil) { recorder.add($0) }
        let names = { (i: Int) in (s.bodies[i]["tools"]?.array ?? []).compactMap { $0["name"]?.string } }
        #expect(names(0).contains("web_search") && !names(1).contains("web_search"))
        #expect(
            recorder.events.contains {
                if case .notice(let n) = $0 { return n.contains("Web search is turned off") }; return false
            })
        #expect(s.bodies.count == 3)
        #expect(s.bodies[2]["messages"]?.array?.last?["role"] == "assistant")
        #expect(b.history.map { $0["role"]?.string ?? "" } == ["user", "assistant"])
        #expect(b.history.last?["content"]?.array?.map { $0["type"]?.string ?? "" } == ["server_tool_use", "text"])
    }
}
