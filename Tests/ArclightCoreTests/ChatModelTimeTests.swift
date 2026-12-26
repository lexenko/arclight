import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatModelTimeTests {
    private func at(_ time: Double) -> Date { Date(timeIntervalSince1970: time) }

    @Test func overlappingToolsExcludeTheWholeIntervalAcrossBothBackends() throws {
        var hermes = HermesUpdateParser()
        var codex = CodexStreamParser(idScope: "")
        hermes.beginTurn(now: at(0))
        _ = codex.feed(Data(#"{"type":"turn.started"}"#.utf8), now: at(0))
        // Model runs from 0–2 and 8–11, with two overlapping tools from 2–8.
        for (time, id, starting) in [(2.0, "a", true), (3, "b", true), (5, "a", false), (8, "b", false)] {
            let event: JSONValue = [
                "sessionUpdate": starting ? "tool_call" : "tool_call_update",
                "toolCallId": .string(id), "title": "measure", "status": starting ? "in_progress" : "completed",
            ]
            let item: JSONValue = [
                "type": starting ? "item.started" : "item.completed",
                "item": ["id": .string(id), "type": id == "a" ? "mcp_tool_call" : "web_search", "tool": "measure"],
            ]
            let data = try JSONEncoder().encode(item)
            let h = hermes.feed(event, now: at(time))
            let c = codex.feed(data, now: at(time))
            #expect(h.count == 1 && c.count == 1)
            #expect(codex.feed(data, now: at(time)).isEmpty)
            if !starting { #expect(hermes.feed(event, now: at(time)).isEmpty) }
            if time == 5 {
                _ = hermes.feed(["sessionUpdate": "agent_message_chunk", "content": ["text": "pending"]], now: at(6))
                _ = codex.feed(
                    Data(#"{"type":"item.updated","item":{"id":"msg","type":"agent_message","text":"pending"}}"#.utf8),
                    now: at(6))
            }
        }
        let events = codex.feed(Data(#"{"type":"turn.completed","usage":{"output_tokens":50}}"#.utf8), now: at(11))
        guard case .usage(let usage) = events.first else {
            Issue.record("Expected turn usage")
            return
        }
        #expect(usage.modelTime == 5)
        #expect(hermes.finalizeModelTime(now: at(11)) == 5)
    }

    @Test func partialMessagesOnlyPublishTheNewSuffixAndOpenReasoningOnce() throws {
        var parser = CodexStreamParser()
        func feed(_ kind: String, _ text: String, done: Bool = false) throws -> [ChatEvent] {
            let value: JSONValue = [
                "type": done ? "item.completed" : "item.updated",
                "item": ["id": "a", "type": .string(kind), "text": .string(text)],
            ]
            return parser.feed(try JSONEncoder().encode(value))
        }
        let initial = try feed("reasoning", "")
        guard case .thinking("") = initial.first else { Issue.record("Missing start"); return }
        #expect(try feed("reasoning", "").isEmpty)
        _ = try feed("agent_message", "One")
        _ = try feed("reasoning", "check")
        #expect(try feed("agent_message", "One").isEmpty)
        guard case .thinking(" two") = try feed("reasoning", "check two", done: true).first,
            case .text(" more") = try feed("agent_message", "One more", done: true).first
        else { Issue.record("An incremental event repeated or lost text"); return }
    }
}
