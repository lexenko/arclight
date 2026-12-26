import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension AudioListenTests {
    @Test func temporaryMuteLetsEitherClientCompareTheSameEdit() async throws {
        try await offPool {
            let project = try TempProject("phrase", scenes: [Scene(id: "s", duration: 2)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let place = try #require(server.tools.first { $0.name == "sound_import" })
            _ = try place.run(["sound": "foley-pad", "scene": "s", "at": 0, "id": "touch"])
            let one = try listen.run(["scene": "s"])
            _ = try place.run(["sound": "foley-glass", "scene": "s", "at": 1, "id": "ring"])
            let both = try listen.run(["scene": "s"])
            let without = try listen.run(["scene": "s", "omit": ["ring"]])
            #expect(one.last?["data"] == without.last?["data"])
            #expect(both.last?["data"] != one.last?["data"])
            let silentClient = MCPServer(projectPath: project.url.path, chat: true)
            let check = try #require(silentClient.tools.first { $0.name == "mix_check" })
            let report = try check.run(["scene": "s", "omit": ["ring"], "picture": true, "from": 0.05, "to": 1.8])
            let text = try #require(report.last?["text"]?.string)
            #expect(text.contains("Temporary mute") && text.contains("touch") && !text.contains("ring  "))
            #expect(report.first?["type"] == "image")
            #expect(throws: ToolError.self) { try check.run(["scenes": ["s"], "omit": ["ring"]]) }
            for value: JSONValue in [[], ["unknown"], ["ring", "ring"], ["touch", false], "ring"] {
                #expect(throws: ToolError.self) { try check.run(["scene": "s", "omit": value]) }
                #expect(throws: ToolError.self) { try listen.run(["scene": "s", "omit": value]) }
            }
            try project.store.reload()
            let saved = try project.store.scene("s")
            #expect(saved.sounds?.count == 2 && saved.sound("ring")?.mute != true)
            #expect(try listen.run(["scene": "s"]).last?["data"] == both.last?["data"])
        }
    }
}

extension AudioListenTests {
    @Test(.requiresMetal) func changedPartsAreMissingFromSoloAndOnlyReturnedTogetherWithConsent() async throws {
        try await offPool {
            let project = try TempProject("motion", scenes: [Scene(id: "s", duration: 5)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let place = try #require(server.tools.first { $0.name == "sound_import" })
            let phrase = try #require(server.tools.first { $0.name == "sound_phrase" })
            let check = try #require(server.tools.first { $0.name == "mix_check" })
            _ = try place.run(["sound": "foley-pad", "scene": "s", "at": 0, "id": "touch"])
            let texture: JSONValue = [
                "curve": [[0, 0], [0.4, 1, 2, 0.2], [1, 0]], "grain": 0.035, "density": 102, "peak": -16,
            ]
            _ = try phrase.run([
                "scene": "s", "parts": [["id": "move", "at": 2, "voice": "foley-veil", "texture": texture]],
            ])
            let solo = try listen.run(["scene": "s", "scope": "foley"])
            #expect(solo.first?["text"]?.string?.contains("NOT HEARD") == true)
            #expect(solo.first?["text"]?.string?.contains("move") == true)
            #expect(throws: ToolError.self) {
                try listen.run(["scene": "s", "scope": "foley", "start": 2, "duration": 1])
            }
            let cuts: [String: JSONValue] = ["scene": "s", "windows": [[0, 0.5], [2, 1]]]
            #expect(throws: ToolError.self) { try listen.run(cuts) }
            #expect(server.lastMixAudition == nil)
            server.authorization.approve = { req in
                req.capability == .audioReview && req.detail.contains("0–0.5s") && req.detail.contains("2–3s")
            }
            let result = try listen.run(cuts.merging(["picture": true]) { _, new in new })
            #expect(result.contains { $0["type"] == "image" })
            let data = try #require(result.last?["data"]?.string.flatMap { Data(base64Encoded: $0) })
            let chunk = try #require(data.range(of: Data("data".utf8)))
            let pcm = data.dropFirst(chunk.upperBound + 4)
            #expect(pcm.count == 52800)
            #expect(pcm.dropFirst(16000).prefix(4800).allSatisfy { $0 == 0 })
            #expect(pcm.suffix(32000).contains { $0 != 0 })
            #expect(server.lastMixAudition?.scene == "s")
            _ = try phrase.run(["scene": "s", "parts": [["id": "move", "replace": true, "voice": "foley-stone"]]])
            let report = try check.run(["scene": "s"])
            #expect(report.last?["text"]?.string?.contains("before this edit") == true)
            let saved = try #require(server.store?.scene("s").sound("move")?.phrase)
            #expect(saved.texture != nil && saved.voice == "foley-stone")
            for value: JSONValue in [
                [], [[0, 1]], [[0, 1], [1, true]], [[0, 8], [1, 7]], [[0, 1], [9, 1]], [[0, 1], [1, -1]],
            ] {
                #expect(throws: ToolError.self) { try listen.run(["scene": "s", "windows": value]) }
            }
            #expect(throws: ToolError.self) { try listen.run(["take": "foley-pad", "windows": [[0, 1], [2, 1]]]) }
            #expect(throws: ToolError.self) {
                try listen.run(["scene": "s", "windows": [[0, 1], [2, 1]], "start": 0])
            }
        }
    }

    @Test func textureIsBoundedRepeatableAndFollowsTheGesture() throws {
        let texture = SoundTexture(
            curve: [[0, 0, 0, -1], [0.14, 1, 2, -1], [0.4, 0], [0.8, 0], [0.92, 1, -4, 1], [1, 0, 0, 1]], grain: 0.016,
            density: 180, peak: -12)
        let score = SoundPhrase(voice: "foley-stone", notes: [], texture: texture)
        let rendered = try score.render(available: 1)
        #expect(rendered == (try score.render(available: 1)))
        #expect(rendered.count == 48000 && abs(rendered.peak - 0.25119) < 0.0001)
        #expect(rendered.l[22000...35000].allSatisfy { $0 == 0 })
        #expect(rendered.r.prefix(4800).allSatisfy { $0 == 0 })
        #expect(rendered.l.first == 0 && rendered.r.last == 0)
        #expect(throws: (any Error).self) { try score.render(available: 0.5) }
        for curve: [[Double]] in [
            [], [[0, 0], [0, 1]], [[0, 1], [2, 1], [1, 1]], [[0, 1], [1, 1, 50]], [[0, 0], [1, 0]],
            [[0, 1], [1, 1, 0, 2]], [[0, 1], [1, Double.nan]], [[0, 1], [0.000001, 1]],
        ] {
            let bad = SoundTexture(curve: curve, grain: 0.03, density: 45, peak: -20)
            #expect(throws: (any Error).self) { try bad.render(rendered, available: 2) }
        }
    }
}

extension AudioListenTests {
    @Test func intensityRestoresTheExactArrangementAndProtectsSpeech() async throws {
        try await offPool {
            let project = try TempProject("layers", scenes: [Scene(id: "s", duration: 2)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let write = try #require(server.tools.first { $0.name == "sound_phrase" })
            _ = try write.run([
                "scene": "s",
                "parts": [
                    ["id": "land", "voice": "pizz", "notes": [[0, 50, -12]]],
                    ["id": "answer", "voice": "bass", "minimumIntensity": "balanced", "notes": [[0.45, 42, -15]]],
                    ["id": "turn", "voice": "wood", "minimumIntensity": "full", "notes": [[0.8, 0, -15]]],
                    [
                        "id": "spoken", "role": "voice", "voice": "bell", "minimumIntensity": "full",
                        "notes": [[1.2, 86, -15]],
                    ],
                    ["id": "muted", "mute": true, "voice": "snap", "notes": [[1.4, 0, -10]]],
                ],
            ])
            let store = try #require(server.store)
            let initial = try store.scene("s")
            func mix(_ s: Scene) -> SceneMix.Rendered { SceneMix.render(s, assets: store.assetsURL) }
            func level(_ s: Scene, _ value: JSONValue) throws -> Scene {
                try SceneOps.apply([["op": "scene", "soundIntensity": value]], to: s).scene
            }
            let full = mix(initial)
            let sparse = try level(initial, "sparse")
            let middle = try level(sparse, "balanced")
            let restored = try level(middle, "full")
            #expect(sparse.audibleClips.compactMap(\.id) == ["land", "spoken"])
            #expect(mix(sparse).stems.map(\.id) == ["land", "spoken"])
            #expect(mix(middle).stems.map(\.id) == ["land", "answer", "spoken"])
            #expect(mix(restored).mix == full.mix)
            #expect(restored.sounds == initial.sounds)
            #expect(try level(restored, .null).soundIntensity == nil)
            #expect(throws: (any Error).self) { try level(initial, "loud") }
            let export = try ProjectSound.exportMix(
                scenes: [sparse], counts: [60], fps: 30, project: store.project, assets: store.assetsURL)
            #expect(export == SceneMix.master(mix(sparse).mix))
        }
    }
}

extension AudioListenTests {
    @Test(.requiresMetal) func draftMixPairsPictureWithAudioUnlessOptedOut() async throws {
        try await offPool {
            var scene = Scene(id: "pitch", duration: 1, nodes: [Node(id: "a", type: "shape")])
            scene.draft = true
            let project = try TempProject("paired", scenes: [scene])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let place = try #require(server.tools.first { $0.name == "sound_import" })
            _ = try place.run(["sound": "foley-pad", "scene": "pitch", "at": 0, "id": "touch"])
            let paired = try listen.run(["scene": "pitch"])
            #expect(paired.contains { $0["type"] == "image" })
            #expect(server.lastMixAudition?.withPicture == true)
            let alone = try listen.run(["scene": "pitch", "picture": false])
            #expect(!alone.contains { $0["type"] == "image" })
            #expect(alone.last?["data"] == paired.last?["data"])
            #expect(server.lastMixAudition?.withPicture == false)
            #expect(alone.first?["text"]?.string?.contains("Audio alone") == true)
        }
    }
}

extension AudioListenTests {
    @Test func invalidOrDeniedAuditionsPreserveTheLastReturnedMixAndEdit() async throws {
        try await offPool {
            let project = try TempProject("listen-reject")
            defer { project.remove() }
            var scene = Scene(id: "s", duration: 1)
            let source = project.store.assetsURL.appendingPathComponent("guide.wav")
            let samples = (0..<48000).map { Float(sin(Double($0) * 0.2) * 0.01) }
            try AudioFiles.writeWAV(samples, sampleRate: Stereo.rate, to: source)
            scene.audio = AudioRef(src: "guide.wav")
            try project.store.save(scene: scene)

            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let before = try project.store.scene("s")
            server.authorization.approve = { $0.capability == .audioReview }
            _ = try server.runTool("audio_listen", ["scene": "s", "duration": 0.2])
            let previous = try #require(server.lastMixAudition)
            server.authorization.approve = { _ in
                Issue.record("Invalid audition reached authorization")
                return false
            }
            let rejected: [[String: JSONValue]] = [
                ["take": "foley-pad"], ["takes": ["foley-pad"]], ["picture": "true"],
                ["windows": [[0, 0.1], [0.5, 0.1]], "duration": 1],
                ["compare": true], ["compare": "true", "omit": ["tap"]],
                ["recast": ["id": "tap"]], ["omit": []], ["scope": "foley"],
            ]
            for options in rejected {
                let request = options.merging(["scene": "s"]) { _, value in value }
                #expect(throws: ToolError.self) { try server.runTool("audio_listen", request) }
            }
            server.authorization.approve = { _ in false }
            #expect(throws: ToolError.self) {
                try server.runTool("audio_listen", ["scene": "s", "start": 0.4, "duration": 0.2])
            }
            let last = try #require(server.lastMixAudition)
            #expect(last == previous)
            try project.store.reload()
            #expect(try project.store.scene("s") == before)
        }
    }
}
