import Foundation
import Testing

@testable import ArclightCore

@Suite struct CodexUsageDeltaTests {
    private func completed(_ usage: String?) -> Data {
        if let usage { return Data("{\"type\":\"turn.completed\",\"usage\":\(usage)}".utf8) }
        return Data("{\"type\":\"turn.completed\"}".utf8)
    }

    private func usages(_ events: [ChatEvent]) -> [ChatUsage] {
        events.compactMap { e -> ChatUsage? in
            if case .usage(let u) = e { return u }
            return nil
        }
    }

    @Test func firstTurnCountsTheFullUsage() {
        var p = CodexStreamParser()
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        let events = p.feed(
            completed(
                "{\"input_tokens\":1000,\"cached_input_tokens\":600,\"cache_write_input_tokens\":200,\"output_tokens\":150}"
            ))
        #expect(
            usages(events).map(\.tokens) == [ChatTokens(input: 200, output: 150, cacheRead: 600, cacheWrite: 200)])
        #expect(p.lastSessionTokens == ChatTokens(input: 200, output: 150, cacheRead: 600, cacheWrite: 200))
    }

    @Test func continuingTurnSubtractsEveryCumulativeCounter() {
        var p = CodexStreamParser(
            priorSessionTokens: ChatTokens(input: 200, output: 150, cacheRead: 600, cacheWrite: 200))
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        let events = p.feed(
            completed(
                "{\"input_tokens\":2500,\"cached_input_tokens\":1800,\"cache_write_input_tokens\":250,\"output_tokens\":300}"
            ))
        #expect(
            usages(events).map(\.tokens) == [ChatTokens(input: 250, output: 150, cacheRead: 1200, cacheWrite: 50)])
    }

    @Test func smallerCountersFallBackToTheFullUsage() {
        var p = CodexStreamParser(
            priorSessionTokens: ChatTokens(input: 500, output: 300, cacheRead: 1000))
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        let events = p.feed(
            completed("{\"input_tokens\":400,\"cached_input_tokens\":100,\"output_tokens\":50}"))
        #expect(usages(events).map(\.tokens) == [ChatTokens(input: 300, output: 50, cacheRead: 100)])
    }

    @Test func promptResetKeepsOnlyTheFreshOutput() {
        var p = CodexStreamParser(
            priorSessionTokens: ChatTokens(input: 400, output: 150, cacheRead: 600))
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        let events = p.feed(
            completed("{\"input_tokens\":500,\"cached_input_tokens\":0,\"output_tokens\":200}"))
        #expect(usages(events).map(\.tokens) == [ChatTokens(input: 500, output: 50)])
        #expect(p.lastSessionTokens == ChatTokens(input: 500, output: 200))
    }

    @Test func missingUsageEmitsNoTokens() {
        var p = CodexStreamParser()
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        #expect(p.feed(completed(nil)).isEmpty)
        #expect(p.lastSessionTokens.isEmpty)
    }

    @Test func repeatedIdenticalUsageEmitsNoSecondDelta() {
        var p = CodexStreamParser()
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        let usage = "{\"input_tokens\":1000,\"cached_input_tokens\":600,\"output_tokens\":150}"
        #expect(usages(p.feed(completed(usage))).count == 1)
        _ = p.feed(Data("{\"type\":\"turn.started\"}".utf8))
        #expect(p.feed(completed(usage)).isEmpty)
    }
}
