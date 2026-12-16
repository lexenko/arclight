import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

/// Anonymized local replay of a representative session: a 24-scene project, a multi-scene
/// edit with a stale-revision correction, a mixed-sound revision, and a provider switch.
/// Synthetic fixtures only (generated tone/silence, no network, no private rollouts).
/// Token/usage fields are reported honestly: a synthetic replay has no provider usage, so
/// tokens stay unavailable; calls, bytes, images, latency and corrections are measured.
@Suite(.serialized) struct SceneReplayBenchmarkTests {
    private struct Metrics {
        var calls = 0
        var responseBytes = 0
        var images = 0
        var corrections = 0
        var contextBytes = 0
        var peakContextBytes = 0
        var latency: [String: Double] = [:]
        var transcript: ChatTranscript = ChatTranscript()

        mutating func record(_ name: String, _ result: (text: String, images: Int, bytes: Int), seconds: Double) {
            calls += 1
            responseBytes += result.bytes
            images += result.images
            contextBytes += result.text.utf8.count
            peakContextBytes = max(peakContextBytes, contextBytes)
            latency[name, default: 0] += seconds
            transcript.apply(.toolStart(id: "t\(calls)", name: name, input: "{}"))
            transcript.apply(.toolEnd(id: "t\(calls)", ok: true, summary: String(result.text.prefix(200)), image: nil))
        }
    }

    private func replayScene(_ i: Int) -> ArclightCore.Scene {
        var s = ArclightCore.Scene(id: String(format: "s%02d", i), duration: 4)
        s.nodes = [
            Node(id: "title", type: "text", props: ["text": .value(.string("Scene \(i)")), "size": .value(48)]),
            Node(id: "bg", type: "shape", props: ["fill": .value("#101010")]),
        ]
        if i % 3 == 0 {
            s.audio = AudioRef(src: "tone.wav")
            var clip = AudioRef(src: "silent.wav"); clip.id = "amb"; clip.offset = 1; clip.gain = 0.5
            s.sounds = [clip]
        }
        return s
    }

    @Test(.requiresMetal) func replayMeasuresBatchSavingsHandoffAndSoundEdits() throws {
        let tp = try TempProject("replay", name: "replay")
        defer { tp.remove() }
        let store = tp.store
        for i in 0..<24 { try store.save(scene: replayScene(i)) }
        try tone(store.assetsURL.appendingPathComponent("tone.wav"), seconds: 2)
        try tone(store.assetsURL.appendingPathComponent("silent.wav"), seconds: 2, amplitude: { _ in 0 })

        let server = MCPServer(projectPath: tp.url.path)
        var m = Metrics()
        m.transcript.items.append(ChatItem(kind: .user, text: "Build a 24-scene reel, revise sound, switch provider."))
        m.transcript.beginTurn(item: nil, backend: .api, model: "fixture-api")

        func call(_ name: String, _ args: [String: JSONValue], _ phase: String) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            let start = Date()
            let blocks = try tool.run(args)
            let seconds = Date().timeIntervalSince(start)
            var text = ""; var images = 0; var bytes = 0
            for b in blocks {
                if let t = b.object?["text"]?.string { text += t; bytes += t.utf8.count }
                if b.object?["type"]?.string == "image", let d = b.object?["data"]?.string {
                    images += 1; bytes += d.utf8.count
                }
            }
            m.record(name, (text, images, bytes), seconds: seconds)
            return text
        }

        // Phase A: one batch read vs 24 per-scene reads.
        let batchRead = try call("scene_get", ["scenes": ["*"], "detail": "tree"], "A.batchRead")
        #expect(batchRead.contains("s00") && batchRead.contains("s23"))
        var baselineBytes = 0
        let baselineStart = Date()
        for i in 0..<24 {
            let tool = try #require(server.tools.first { $0.name == "scene_get" })
            let blocks = try tool.run(["scene": .string(String(format: "s%02d", i))])
            let text = blocks.compactMap { $0.object?["text"]?.string }.joined()
            baselineBytes += text.utf8.count
            m.calls += 1
            m.responseBytes += text.utf8.count
        }
        m.latency["A.baselineReads"] = Date().timeIntervalSince(baselineStart)
        let batchBytes = batchRead.utf8.count
        #expect(batchBytes < baselineBytes, "batch tree read is smaller than 24 outlines")

        // Phase B: multi-scene batch edit with one stale revision, then a retry (a correction).
        try store.reload()
        var edits: [JSONValue] = []
        for i in 0..<6 {
            let id = String(format: "s%02d", i)
            edits.append([
                "scene": .string(id), "rev": .number(Double(store.scenes[id]!.rev)),
                "ops": [["op": "set", "id": "title", "size": 64], ["op": "scene", "duration": 5]],
            ])
        }
        edits.append(["scene": "s06", "rev": 999, "ops": [["op": "set", "id": "title", "size": 64]]])
        let batchEdit = try call("scene_apply", ["edits": .array(edits)], "B.batchEdit")
        #expect(batchEdit.contains("6 saved, 1 failed"))
        #expect(batchEdit.contains("stale rev"))
        m.corrections += 1
        try store.reload()
        let retry = try call(
            "scene_apply",
            [
                "edits": [
                    [
                        "scene": "s06", "rev": .number(Double(store.scenes["s06"]!.rev)),
                        "ops": [["op": "set", "id": "title", "size": 64]],
                    ]
                ]
            ],
            "B.retry")
        #expect(retry.contains("1 saved, 0 failed"))

        // Phase C: mixed-sound revision across scenes, then a mix check with a lane image.
        try store.reload()
        var soundEdits: [JSONValue] = []
        for i in stride(from: 0, to: 9, by: 3) {
            let id = String(format: "s%02d", i)
            soundEdits.append([
                "scene": .string(id), "rev": .number(Double(store.scenes[id]!.rev)),
                "ops": [
                    ["op": "sound", "id": "whoosh", "src": "tone.wav", "offset": 2, "gain": 0.6],
                    ["op": "sound", "id": "amb", "gain": 0.3],
                    ["op": "scene", "loudness": -14],
                ],
            ])
        }
        let soundReport = try call("scene_apply", ["edits": .array(soundEdits)], "C.soundEdit")
        #expect(soundReport.contains("3 saved, 0 failed"))
        let mix = try call("mix_check", ["scene": "s00", "image": true], "C.mixCheck")
        #expect(mix.contains("s00"))
        #expect(m.images >= 1, "mix_check returned a lane image")

        // Phase D: provider switch and backend handoff.
        m.transcript.endTurn(.done)
        m.transcript.beginTurn(item: nil, backend: .codex, model: "fixture-codex")
        _ = try call(
            "scene_get", ["scenes": ["s00", "s01"], "detail": "outline", "section": "meta"], "D.postSwitchRead")
        m.transcript.endTurn(.done)
        let handoff = try #require(m.transcript.handoff(excluding: nil))
        #expect(handoff.contains("scene_apply") && handoff.contains("conversation_handoff"))
        #expect(handoff.utf8.count <= 6000, "handoff stays within its budget")
        #expect(m.transcript.turns.map(\.backend) == [.api, .codex])

        // Honest accounting: no provider usage in a synthetic replay.
        #expect(m.transcript.totalTokens.isEmpty, "tokens are unavailable offline, not estimated")
        let transcriptData = try JSONEncoder().encode(m.transcript)
        let transcriptBytes = transcriptData.count
        let decoded = try JSONDecoder().decode(ChatTranscript.self, from: transcriptData)
        #expect(decoded.items.count == m.transcript.items.count)

        let totalLatency = m.latency.values.reduce(0, +)
        let report = """
            [replay benchmark] 24 scenes, synthetic fixtures
            tool calls: \(m.calls) (batch read 1 vs baseline 24; batch edit 1; retry 1; sound edit 1; mix 1)
            response bytes: \(m.responseBytes) | batch tree read: \(batchBytes) B vs 24 outlines: \(baselineBytes) B \
            (\(String(format: "%.1f", 100 * (1 - Double(batchBytes) / Double(baselineBytes))))% smaller)
            images: \(m.images) | user corrections: \(m.corrections)
            transcript bytes (bounded): \(transcriptBytes) | peak context (byte proxy, not tokens): \(m.peakContextBytes)
            handoff bytes: \(handoff.utf8.count) | backends: api -> codex
            tokens: unavailable (synthetic replay, no provider usage); cached/uncached input not measured
            latency ms: \(m.latency.map { "\($0.key)=\(String(format: "%.1f", $0.value * 1000))" }.sorted().joined(separator: ", "))
            total measured latency: \(String(format: "%.1f", totalLatency * 1000)) ms
            note: delivery-resolution quality and listening across edits remain manual acceptance checks.
            """
        print(report)
        #expect(m.calls >= 30)
        #expect(totalLatency >= 0)
    }
}
