import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatProviderNumberTests {
    @Test func invalidCountsAreSkippedWithoutLosingValidFields() throws {
        for invalid: JSONValue in ["NaN", "infinity", 1e200, -1, 1.25, true] {
            let counters: JSONValue = ["input_tokens": invalid, "output_tokens": "34"]
            var tokens = ChatTokens(input: 7)
            tokens.merge(api: counters)
            #expect(tokens == ChatTokens(input: 7, output: 34))
            let cli = CLIStreamParser.turnUsage(["num_turns": invalid, "usage": counters], model: "test")
            #expect(cli?.requests == nil)
            #expect(cli?.tokens == ChatTokens(output: 34))

            let completed: JSONValue = ["type": "turn.completed", "usage": counters]
            var codex = CodexStreamParser()
            let events = codex.feed(try JSONEncoder().encode(completed))
            guard case .usage(let usage) = events.first else {
                Issue.record("Valid output count lost")
                return
            }
            #expect(usage.tokens == ChatTokens(output: 34))
            var hermes = HermesUpdateParser()
            #expect(hermes.feed(["sessionUpdate": "usage_update", "size": invalid, "used": invalid]).isEmpty)
            #expect(hermes.contextWindow == nil)
        }
    }

    @Test func anOversizedIndexCannotBecomeTheFirstReplyOrBlock() throws {
        var openAI = OpenAIStreamAssembler()
        let dropped = try openAI.feed(["choices": [["index": 1e200, "delta": ["content": "ignore"]]]])
        #expect(dropped.isEmpty)
        let kept = try openAI.feed(["choices": [["index": 0, "delta": ["content": "answer"]]]])
        guard case .text("answer") = kept.first else {
            Issue.record("Valid first choice lost")
            return
        }
        var messages = MessageAssembler()
        for raw in [
            #"{"type":"content_block_start","index":1e200,"content_block":{"type":"text","text":"ignore"}}"#,
            #"{"type":"content_block_delta","index":"NaN","delta":{"type":"text_delta","text":"ignore"}}"#,
            #"{"type":"content_block_stop","index":1e200}"#,
        ] {
            let event = try messages.feed(Data(raw.utf8))
            #expect(event == nil)
        }
        _ = try messages.feed(Data(#"{"type":"message_stop"}"#.utf8))
        #expect(messages.message.content.isEmpty)
    }

    @Test func badModelLimitsCannotBreakTheModelPicker() throws {
        let item: JSONValue = [
            "type": "language", "id": "test/model", "tags": ["tool-use"], "slug": "example",
            "context_window": "Infinity", "max_tokens": 1e150,
        ]
        let body: JSONValue = ["data": [item], "models": [item]]
        let encoded = try JSONEncoder().encode(body)
        let option = try #require(VercelGatewayCatalog.parse(encoded).first)
        #expect(option.contextWindow == nil && option.maxTokens == nil)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try encoded.write(to: file)
        let cached = try #require(CodexModelCatalog.parseModelsCache(at: file).first)
        #expect(cached.contextWindow == nil)
    }
}
