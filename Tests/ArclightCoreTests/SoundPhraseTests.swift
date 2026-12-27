import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct SoundPhraseTests {
    @Test func longArrangementIsOneRevisionAndFailedPrintLeavesNoStems() async throws {
        try await offPool {
            let project = try TempProject(scenes: [Scene(id: "s", duration: 48)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path)
            let tool = try #require(server.tools.first { $0.name == "sound_phrase" })
            let store = try #require(server.store)
            let before = try store.scene("s").rev
            let valid: [JSONValue] = (0..<4).map { i in
                [
                    "id": .string("bow\(i)"), "voice": "spiccato", "role": "music",
                    "notes": [[0, 50, -17], [46, .number(55 + Double(i)), -18]],
                ]
            }
            let invalid: JSONValue = ["id": "invalid", "voice": "horn", "notes": [[0, 99, -20]]]
            func assets() -> [String] {
                (try? FileManager.default.contentsOfDirectory(atPath: store.assetsURL.path))?.sorted() ?? []
            }
            let original = assets()
            #expect(throws: (any Error).self) {
                try tool.run(["scene": "s", "parts": [valid[0], invalid]])
            }
            #expect(try store.scene("s").rev == before)
            #expect(assets() == original)
            let result = try tool.run(["scene": "s", "parts": .array(valid)])
            #expect(result.first?["text"]?.string?.contains(#"scope:"music""#) == true)
            let saved = try store.scene("s")
            #expect(saved.rev == before + 1)
            #expect(saved.sounds?.count == 4)
            #expect(assets().filter { $0.hasSuffix(".wav") }.count == 4)
            for ref in saved.sounds ?? [] {
                let wav = try Stereo.read(store.assetsURL.appendingPathComponent(ref.src))
                #expect(wav.duration > 46)
                #expect(ref.phrase?.notes.count == 2)
            }
        }
    }

    @Test func recordedVoicesHaveUsableAttacks() throws {
        let voices = Set(InstrumentTake.all.map(\.voice))
        #expect(
            voices
                == Set([
                    "marimba", "bass", "pizz", "pluck", "harp", "piano", "clarinet", "flute", "bell", "wood", "shaker",
                    "kick", "log", "snare", "keys", "pulse", "bloom", "bubble", "thud", "snap", "cello", "breath",
                    "bassoon",
                ]))
        #expect(Set(InstrumentTake.all.map(\.id)).count == InstrumentTake.all.count)
        for t in InstrumentTake.all {
            let input = try Stereo.read(t.asset)
            #expect((0..<input.duration).contains(t.contact))
            #expect(input.peak > 0.1 && input.peak < 1)
            #expect(t.midi == 0 || (24...108).contains(t.midi))
        }
    }

    @Test func playsNotesAtContactsWithDynamics() throws {
        let line = SoundPhrase(voice: "marimba", bpm: 120, notes: [[1, 60, -12, 0.35, -1], [2, 72, -24, 0.35, 1]])
        let audio = try line.render(available: 2)
        #expect(audio.count == 56400)
        #expect(audio.l.firstIndex(where: { abs($0) > 0.01 }).map { abs($0 - 24000) < 144 } == true)
        #expect(audio.r.firstIndex(where: { abs($0) > 0.01 }).map { abs($0 - 48000) < 144 } == true)
        #expect(audio.l[34500...].allSatisfy { $0 == 0 })
        let ratio = audio.l.map(abs).max()! / audio.r.map(abs).max()!
        #expect(abs(ratio - 4) < 0.1)
        #expect(try line.render(available: 2) == audio)
    }

    @Test func pitchChangesSpeedWhileRetainingSampleSync() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        var a = [Float](repeating: 0, count: 48000)
        for j in 0..<480 { a[24000 + j] = Float(sin(Double(j) * 0.23)) }
        try AudioFiles.writeWAV(a, sampleRate: 48000, to: tmp)
        for semitones in [-12.0, 0, 12] {
            let line = SoundPhrase(sample: "a.wav", slice: [0.3, 0.5, 0.7], notes: [[0.7, semitones, -14]])
            let audio = try line.render(resolvedSample: tmp, available: 2)
            #expect(audio.l.firstIndex(where: { abs($0) > 0.03 }).map { abs($0 - 33600) < 32 } == true)
        }
    }

    @Test func shortGatesAllowADenseChordPart() throws {
        var notes = [[Double]]()
        for beat in 0..<48 {
            for pitch in [48.0, 55, 60, 63] { notes.append([Double(beat), pitch, -24, 0.45]) }
        }
        let part = SoundPhrase(voice: "piano", bpm: 120, notes: notes)
        let audio = try part.render(available: 24)
        #expect(abs(audio.duration - 23.725) < 0.001)
        #expect(audio.peak > 0.02)
    }

    @Test func rejectsInvalidScores() throws {
        for notes in [
            [], [[.nan, 62, -5]], [[1, 1, -7]], [[0, -200, -14]], [[0, 63, 20]], [[0, 60, -4, 0, -2]],
            [[0, 60, -4, -1]], [[0, 60]], Array(repeating: [0, 60, -14], count: SoundPhrase.maximumNotes + 1),
        ] as [[[Double]]] {
            #expect(throws: (any Error).self) { try SoundPhrase(voice: "flute", notes: notes).render(available: 1) }
        }
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "../file", notes: [[0, 0, -10]]).render(available: 2)
        }
        #expect(try SoundPhrase(voice: "foley-cream", notes: [[0.3, -4, -18]]).render(available: 2).peak > 0.08)
    }

    @Test func auditionUsesOnlyBundledVoicesWithoutAProject() throws {
        let server = MCPServer(projectPath: nil, chat: true, audioInput: true)
        let listen = try #require(server.tools.first { $0.name == "audio_listen" })
        let part: JSONValue = ["voice": "keys", "notes": [[0, 60, -17], [0.15, 67, -16]]]
        let response = try listen.run(["phrase": part])
        #expect(response.last?["type"] == "audio")
        for args: [String: JSONValue] in [
            ["phrase": part, "scene": "main"], ["phrase": part, "take": "foley-cream"],
            ["phrase": ["sample": "private.wav", "slice": [0, 0, 1], "notes": [[0, 0, -20]]]],
            ["phrase": part, "duration": 16], ["phrase": part, "omit": ["line"]],
        ] {
            #expect(throws: (any Error).self) { try listen.run(args) }
        }
    }

    @Test func revisionsAreIndependentAndRetainMixDecisions() async throws {
        try await offPool {
            let project = try TempProject("scoring", scenes: [Scene(id: "s", duration: 3)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let tool = try #require(server.tools.first { $0.name == "sound_phrase" })
            let store = try #require(server.store)
            let before = try store.scene("s")
            let one: JSONValue = [
                "id": "line", "voice": "pizz", "notes": [[0, 56, -15], [0.2, 62, -17]], "gain": 0.6, "role": "music",
                "at": 0.1,
            ]
            let two: JSONValue = ["id": "reply", "voice": "wood", "notes": [[1.1, 0, -18]]]
            let high: JSONValue = ["id": "pixels", "voice": "pulse", "notes": [[0, 72, -23]]]
            do {
                _ = try tool.run(["scene": "s", "parts": [one, high]])
                Issue.record("Unexpectedly accepted a pitch beyond the recorded range")
            } catch {
                let message = String(describing: error)
                #expect(message.contains("pixels") && message.contains("pulse") && message.contains("31…45.4"))
            }
            #expect(try store.scene("s").rev == before.rev)
            _ = try tool.run(["scene": "s", "parts": [one, two]])
            let saved = try store.scene("s")
            #expect(saved.rev == before.rev + 1)
            #expect(saved.sound("line")?.phrase?.notes.count == 2)
            let summary = SceneBatch.text(saved, detail: .outline, section: .sounds, project: store.project)
            #expect(summary.contains("noteCount") && !summary.contains("\"notes\""))
            let full = SceneBatch.text(saved, detail: .full, section: .sounds, project: store.project)
            #expect(full.contains("\"notes\"") && !full.contains("noteCount"))
            let src = try #require(saved.sound("line")?.src)
            #expect(src.hasPrefix("line") && saved.sound("reply")?.src.hasPrefix("reply") == true)
            let mix = SceneMix.render(saved, assets: store.assetsURL)
            #expect(mix.stems.count == 2 && mix.mix.peak > 0.05)
            for bad: JSONValue in [
                [one], [two, two],
                [["id": "escape", "sample": "../a.wav", "slice": [0, 0, 0.1], "notes": [[0, 0, -10]]]],
                [
                    ["id": "a", "voice": "pizz", "notes": [[1, 50, -22]]],
                    ["id": "bad", "voice": "missing", "notes": [[0, 1, -1]]],
                ],
            ] {
                #expect(throws: (any Error).self) { try tool.run(["scene": "s", "parts": bad]) }
            }
            #expect(try store.scene("s").rev == saved.rev)
            _ = try tool.run([
                "scene": "s", "parts": [["id": "line", "replace": true, "voice": "harp", "notes": [[0, 60, -14]]]],
            ])
            let changed = try ProjectStore(url: project.url).scene("s")
            #expect(changed.sound("line")?.src != src)
            #expect(changed.sound("reply") == saved.sound("reply"))
            #expect(changed.sound("line")?.gain == 0.6 && changed.sound("line")?.offset == 0.1)
            #expect(changed.sound("line")?.phrase?.voice == "harp")
            #expect(FileManager.default.fileExists(atPath: store.assetsURL.appendingPathComponent(src).path))
            _ = try tool.run(["scene": "s", "parts": [["id": "line", "replace": true, "voice": "keys"]]])
            let recast = try store.scene("s")
            #expect(recast.sound("line")?.phrase?.notes == changed.sound("line")?.phrase?.notes)
            #expect(recast.sound("line")?.phrase?.voice == "keys")
            #expect(recast.sound("line")?.gain == 0.6)
            let swapped = try SceneOps.apply([["op": "sound", "id": "line", "src": .string(src)]], to: changed).scene
            #expect(swapped.sound("line")?.phrase == nil)
        }
    }

    @Test func sustainedVoicesSupportLongSwellsAndDynamicsCurves() throws {
        for voice in SoundPhrase.SynthVoice.allCases {
            let midi = (voice.pitchRange.lowerBound + voice.pitchRange.upperBound) / 2
            let phrase = SoundPhrase(
                voice: voice.rawValue,
                notes: [[0, midi, -12, 3.5, 0, 0.8]],
                dynamics: [[0, 0.15], [2.4, 1.0], [3.2, 0.0]])
            let audio = try phrase.render(available: 5)
            #expect(audio.duration >= 3.5, "\(voice) sustained duration")
            #expect(audio.peak > 0.05 && audio.peak <= SceneMix.ceiling, "\(voice) peak")
            #expect(audio.l.allSatisfy(\.isFinite) && audio.r.allSatisfy(\.isFinite), "\(voice) finite")
            // Check crescendo shape on sustained voices and natural decay + subito silence on all voices.
            let early = audio.l[0..<24000].map(abs).max() ?? 0
            let swell = audio.l[96000..<120000].map(abs).max() ?? 0
            let drop = audio.l[156000..<min(audio.count, 168000)].map(abs).max() ?? 0
            if voice != .felt {
                #expect(swell > early * 2, "\(voice) crescendo \(early) -> \(swell)")
            } else {
                #expect(swell > 0.03, "felt piano keeps singing sustain at 2s")
            }
            #expect(drop < 0.001, "\(voice) subito silence \(drop)")
        }
        // 6th-column attack swell works on recorded sustained instruments too.
        let celloSwell = SoundPhrase(voice: "cello", notes: [[0, 57, -12, 1.8, 0, 0.9]])
        let celloAudio = try celloSwell.render(available: 3)
        let celloStart = celloAudio.l[0..<4800].map(abs).max() ?? 0
        let celloMid = celloAudio.l[36000..<56000].map(abs).max() ?? 0
        #expect(celloMid > celloStart * 4)
        // Reject invalid dynamics or out-of-range synth pitches.
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 12, -12, 2]]).render(available: 3)
        }
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 60, -12, 2]], dynamics: [[0, 1]]).render(available: 3)
        }
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 60, -12, 2]], dynamics: [[1, 0.5], [0.5, 1]]).render(
                available: 3)
        }
    }
}
