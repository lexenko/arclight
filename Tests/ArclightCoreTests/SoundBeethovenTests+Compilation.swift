import Accelerate
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension SoundBeethovenTests {
    // MARK: - 3. sound_score MCP tool

    private func planArgs(mode: String = "preview", planHash: String? = nil) -> [String: JSONValue] {
        var args: [String: JSONValue] = [
            "scene": "s",
            "id": "gather",
            "mode": .string(mode),
            "seed": 17,
            "clock": [
                "from": 4, "to": 12, "beats": 12, "shape": "linearBPM", "bpm": [60, 120],
            ],
            "harmony": [
                "key": "D minor",
                "chords": ["i(add9)", "VImaj7", "iv6", "Vsus4"],
                "beats": [4, 4, 2, 2],
                "voicing": "open",
                "commonTones": "tie",
            ],
            "parts": [
                [
                    "id": "body", "role": "music", "voice": "strings", "play": "harmony", "voices": 3,
                    "range": [48, 76],
                ],
                [
                    "id": "reply", "role": "music", "voice": "felt", "play": "answer", "source": "body.top",
                    "delayBeats": 1, "motion": "contrary", "where": "gaps", "range": [57, 79], "maxLeap": 5,
                ],
            ],
        ]
        if let planHash { args["planHash"] = .string(planHash) }
        return args
    }

    @Test func soundScoreCompilesPreviewAndCommitsAtomically() async throws {
        try await offPool {
            let project = try TempProject("score", scenes: [Scene(id: "s", duration: 16)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let tool = try #require(server.tools.first { $0.name == "sound_score" })
            let store = try #require(server.store)
            let original = try store.scene("s")

            // Pure compiler: exact clock mapping, deterministic hash, editable phrase data.
            let previewArgs = planArgs()
            let plan = try ScorePlan(json: .object(previewArgs))
            let compiled = try plan.compile()
            #expect(compiled.parts.map(\.id) == ["body", "reply"])
            #expect(compiled.clock.from == 4 && abs(compiled.clock.to - 12) < 1e-9)
            #expect(compiled.hash.count == 16)
            #expect(try plan.compile().hash == compiled.hash)
            let body = try #require(compiled.parts.first { $0.id == "body" })
            let reply = try #require(compiled.parts.first { $0.id == "reply" })
            #expect(body.at == 4 && body.phrase.bpm == nil)
            #expect((9...12).contains(body.phrase.notes.count), "body notes \(body.phrase.notes.count)")
            #expect(body.voicings.count == 4)
            #expect(body.phrase.notes.allSatisfy { $0[0] >= 0 && $0[0] <= 8.0001 })
            #expect(reply.phrase.notes.count >= 2 && reply.phrase.notes.count <= 4)
            #expect(reply.phrase.notes.allSatisfy { (57.0...79.0).contains($0[1]) })
            #expect(reply.phrase.notes.allSatisfy { $0[0] >= 0 && $0[0] <= 8.0001 })
            let replyPitches = reply.phrase.notes.map { Int($0[1]) }
            #expect(zip(replyPitches, replyPitches.dropFirst()).allSatisfy { abs($0 - $1) <= 5 })
            let bodyTop = body.lane.map(\.midi)
            #expect(
                replyPitches.allSatisfy { pitch in
                    // Never simply doubles an active top-line pitch at its onset.
                    !bodyTop.prefix(1).contains(pitch)
                })
            // Every compiled part renders as a valid SoundPhrase.
            for part in compiled.parts {
                let audio = try part.phrase.render(available: 12)
                #expect(audio.peak > 0.02 && audio.peak <= SceneMix.ceiling)
            }

            // Preview writes nothing and reports timings/warnings/hash.
            let preview = try tool.run(previewArgs).compactMap { $0["text"]?.string }.joined(separator: "\n")
            #expect(preview.contains("mode preview") && preview.contains("planHash \(compiled.hash)"))
            #expect(preview.contains("preview only") && preview.contains("body") && preview.contains("reply"))
            #expect(preview.contains("clock 4–12s") && preview.contains("12 beats"))
            #expect(preview.contains("landmarks") && preview.contains("render body"))
            #expect(try store.scene("s") == original)

            // Wrong planHash is rejected without writing.
            #expect(throws: (any Error).self) { try tool.run(planArgs(mode: "commit", planHash: "deadbeefdeadbeef")) }
            #expect(try store.scene("s") == original)

            // Commit writes both WAVs in exactly one revision.
            let commit = try tool.run(planArgs(mode: "commit", planHash: compiled.hash))
                .compactMap { $0["text"]?.string }.joined(separator: "\n")
            let saved = try store.scene("s")
            #expect(saved.rev == original.rev + 1)
            #expect(saved.sounds?.map(\.id) == ["body", "reply"])
            #expect(saved.sound("body")?.phrase != nil && saved.sound("reply")?.phrase != nil)
            #expect(saved.sound("body")?.role == "music" && saved.sound("reply")?.offset == 4)
            #expect(commit.contains("rev \(saved.rev)") && commit.contains("committed plan 'gather'"))
            let assets = store.assetsURL
            for id in ["body", "reply"] {
                let src = try #require(saved.sound(id)?.src)
                #expect(FileManager.default.fileExists(atPath: assets.appendingPathComponent(src).path))
            }
            let mix = SceneMix.render(saved, assets: assets)
            #expect(mix.stems.count == 2 && mix.mix.peak > 0.05)

            // A second bare commit cannot clobber existing ids; replace:true upgrades in one revision.
            #expect(throws: (any Error).self) { try tool.run(planArgs(mode: "commit")) }
            #expect(try store.scene("s").rev == saved.rev)
            var replaceArgs = planArgs(mode: "commit")
            var parts = try #require(replaceArgs["parts"]?.array)
            for index in parts.indices {
                var part = try #require(parts[index].object)
                part["replace"] = true
                parts[index] = .object(part)
            }
            replaceArgs["parts"] = .array(parts)
            _ = try tool.run(replaceArgs)
            #expect(try store.scene("s").rev == saved.rev + 1)
        }
    }

    @Test func soundScoreSupportsRollClockAndRejectsConflicts() async throws {
        try await offPool {
            let project = try TempProject("rollscore", scenes: [Scene(id: "s", duration: 10)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let tool = try #require(server.tools.first { $0.name == "sound_score" })
            let args: [String: JSONValue] = [
                "scene": "s", "id": "rush", "mode": "preview", "seed": 3,
                "clock": [
                    "from": 4, "to": 6, "duration": 2, "shape": "roll", "count": 34, "spacing": [0.12, 0.03],
                ],
                "parts": [
                    ["id": "rush", "role": "music", "voice": "felt", "play": "roll", "pitches": [62, 65, 69, 74]]
                ],
            ]
            let output = try tool.run(args).compactMap { $0["text"]?.string }.joined(separator: "\n")
            #expect(output.contains("roll 34 events") && output.contains("34 notes"))
            #expect(output.contains("preview only") && output.contains("spacing 0.12→0.03s"))
            let plan = try ScorePlan(json: .object(args))
            let compiled = try plan.compile()
            let part = try #require(compiled.parts.first)
            #expect(part.phrase.notes.count == 34)
            #expect(abs(part.phrase.notes.first![0] - 0) < 1e-9)
            #expect(abs(part.phrase.notes.last![0] - 2) < 1e-9)
            let times = part.phrase.notes.map(\.first!)
            let intervals = zip(times, times.dropFirst()).map { $1 - $0 }
            #expect(abs(intervals.first! - 0.12) < 1e-5 && abs(intervals.last! - 0.03) < 1e-5)
            #expect(try part.phrase.render(available: 6).peak > 0.02)
            // Conflict: roll clock ending at scene end or impossible spacing rejects cleanly.
            var late = args
            late["clock"] = [
                "from": 4, "to": 10, "shape": "roll", "count": 34, "spacing": [0.12, 0.03],
            ]
            #expect(throws: (any Error).self) { try tool.run(late) }
            var badHarmony = planArgs()
            badHarmony["harmony"] = [
                "key": "D minor", "chords": ["i(add9)", "Vsus4"], "beats": [4, 4],
            ]
            badHarmony["parts"] = [
                ["id": "body", "role": "music", "voice": "strings", "play": "harmony", "range": [48, 76]]
            ]
            #expect(throws: (any Error).self) {
                try ScorePlan(json: .object(badHarmony)).compile()
            }
            var badTempo = planArgs()
            badTempo["clock"] = [
                "from": 4, "to": 12, "beats": 10, "shape": "linearBPM", "bpm": [60, 120],
            ]
            #expect(throws: (any Error).self) { try ScorePlan(json: .object(badTempo)) }
            // Empty range / SUBTLE source cannot answer: specific conflict.
            var impossible = planArgs()
            impossible["parts"] = [
                ["id": "body", "role": "music", "voice": "strings", "play": "harmony", "range": [48, 76]],
                [
                    "id": "reply", "role": "music", "voice": "felt", "play": "answer", "source": "body.top",
                    "where": "gaps", "range": [70, 71], "maxLeap": 1,
                ],
            ]
            #expect(throws: (any Error).self) {
                try ScorePlan(json: .object(impossible)).compile()
            }
        }
    }
}
