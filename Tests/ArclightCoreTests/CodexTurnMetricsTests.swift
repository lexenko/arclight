import Foundation
import Testing

@testable import ArclightCore

@Suite struct CodexTurnMetricsTests {
    private let started = Date(timeIntervalSince1970: 1_760_000_000)
    private var finished: Date { started.addingTimeInterval(60) }

    private func makeRollout(home: URL, project: URL) throws -> (session: String, file: URL) {
        let ms = Int(started.timeIntervalSince1970 * 1000)
        let raw = String(ms, radix: 16)
        let hex = String(repeating: "0", count: max(0, 12 - raw.count)) + raw
        let session = "\(hex.prefix(8))-\(hex.suffix(4))-4abc-8def-0123456789ab"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let day = home.appendingPathComponent("sessions").appendingPathComponent(formatter.string(from: started))
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        let file = day.appendingPathComponent("rollout-2025-10-09T00-00-00-\(session).jsonl")
        return (session, file)
    }

    private func header(_ session: String, cwd: String) -> String {
        "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(session)\",\"cwd\":\"\(cwd)\"}}"
    }

    private func taskStarted(_ at: Date) -> String {
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\",\"started_at\":\(at.timeIntervalSince1970)}}"
    }

    private func taskComplete(_ at: Date) -> String {
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\",\"completed_at\":\(at.timeIntervalSince1970)}}"
    }

    private func tokenCount(total: Int, reasoning: Int, window: Int = 272_000) -> String {
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"last_token_usage\":"
            + "{\"total_tokens\":\(total),\"reasoning_output_tokens\":\(reasoning)},"
            + "\"model_context_window\":\(window)}}}"
    }

    private func filler(_ n: Int) -> String {
        "{\"type\":\"response_item\",\"payload\":{\"type\":\"function_call_output\",\"output\":\""
            + String(repeating: "x", count: n) + "\"}}"
    }

    private func turn() -> ChatTurn {
        var t = ChatTurn(item: nil, backend: .codex, model: nil, started: started)
        t.finished = finished
        return t
    }

    private func write(_ lines: [String], to file: URL, trailingNewline: Bool = true) throws {
        let text = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        try Data(text.utf8).write(to: file)
    }

    @Test func largeCompactionRecordIsScopedToMatchingTurn() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        let compact = #"{"type":"compacted","payload":{"message":""# + String(repeating: "x", count: 600000) + #""}}"#
        for included in [false, true] {
            var lines = [header(session, cwd: project.path), compact, taskStarted(started)]
            if included { lines.append(compact) }
            try write(lines + [tokenCount(total: 5000, reasoning: 0), taskComplete(finished)], to: file)
            let m = CodexTurnMetrics.read(
                session: session, project: project, turn: turn(), environment: ["CODEX_HOME": home.path])
            #expect(m?.compacted == included)
        }
    }

    @Test func earlyCompactionIsOptionalAndScopedToTheChatProcess() {
        let b = CodexChatBackend(
            executable: URL(fileURLWithPath: "/tmp/codex"), projectPath: "/tmp", serverCommand: "test", session: nil)
        #expect(!b.arguments(resume: nil).contains { $0.contains("auto_compact") })
        b.earlyCompactionWindow = 258400
        #expect(b.arguments(resume: "resume").contains("model_auto_compact_token_limit=206720"))
        b.earlyCompactionWindow = -1
        #expect(!b.arguments(resume: "resume").contains { $0.contains("auto_compact") })
    }

    @Test func metricsSurviveRolloutsLargerThanTheOldTailWindow() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("codex-metrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        var lines = [header(session, cwd: project.path), taskStarted(started)]
        for _ in 0..<30 { lines.append(filler(100_000)) }
        lines += [
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"custom_tool_call\",\"name\":\"image_gen\"}}",
            tokenCount(total: 5000, reasoning: 120),
            taskComplete(finished),
        ]
        try write(lines, to: file)

        let m = try #require(
            CodexTurnMetrics.read(
                session: session, project: project, turn: turn(), environment: ["CODEX_HOME": home.path]))
        #expect(m.context == 5000)
        #expect(m.window == 272_000)
        #expect(m.requests == 1)
        #expect(m.reasoning == 120)
        #expect(m.customCalls == 1)
    }

    @Test func matchingTurnIsFoundBeforeALargerLaterTurn() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("codex-metrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        var lines = [
            header(session, cwd: project.path), taskStarted(started), tokenCount(total: 5000, reasoning: 120),
            taskComplete(finished),
        ]
        lines.append(taskStarted(finished.addingTimeInterval(10)))
        for _ in 0..<30 { lines.append(filler(100_000)) }
        lines += [tokenCount(total: 90_000, reasoning: 900), taskComplete(finished.addingTimeInterval(70))]
        try write(lines, to: file)

        let m = try #require(
            CodexTurnMetrics.read(
                session: session, project: project, turn: turn(), environment: ["CODEX_HOME": home.path]))
        #expect(m.context == 5000)
        #expect(m.requests == 1)
        #expect(m.reasoning == 120)
    }

    @Test func smallRolloutAggregatesRequestsAndReasoning() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("codex-metrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        try write(
            [
                header(session, cwd: project.path), taskStarted(started), tokenCount(total: 3000, reasoning: 40),
                tokenCount(total: 6000, reasoning: 60), taskComplete(finished),
            ], to: file)

        let m = try #require(
            CodexTurnMetrics.read(
                session: session, project: project, turn: turn(), environment: ["CODEX_HOME": home.path]))
        #expect(m.context == 6000)
        #expect(m.requests == 2)
        #expect(m.reasoning == 100)
        #expect(m.customCalls == 0)
    }

    @Test func foreignProjectOrInvalidSessionIsRejected() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("codex-metrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        try write(
            [header(session, cwd: "/somewhere/else"), taskStarted(started), taskComplete(finished)], to: file)
        let env = ["CODEX_HOME": home.path]
        #expect(CodexTurnMetrics.read(session: session, project: project, turn: turn(), environment: env) == nil)
        #expect(CodexTurnMetrics.read(session: "not-a-uuid", project: project, turn: turn(), environment: env) == nil)
    }

    @Test func oversizedMarkerLinesAreSkippedAndUnterminatedFinalLineIsRead() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("codex-metrics-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appendingPathComponent("project")
        let (session, file) = try makeRollout(home: home, project: project)
        let oversized =
            "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"padding\":\""
            + String(repeating: "y", count: 70_000) + "\",\"info\":{\"last_token_usage\":{\"total_tokens\":1},"
            + "\"model_context_window\":272000}}}"
        try write(
            [
                header(session, cwd: project.path), taskStarted(started), oversized,
                tokenCount(total: 4200, reasoning: 7), taskComplete(finished),
            ], to: file, trailingNewline: false)

        let m = try #require(
            CodexTurnMetrics.read(
                session: session, project: project, turn: turn(), environment: ["CODEX_HOME": home.path]))
        #expect(m.context == 4200)
        #expect(m.requests == 1)
        #expect(m.reasoning == 7)
    }
}
