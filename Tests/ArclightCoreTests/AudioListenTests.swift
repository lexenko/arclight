import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct AudioListenTests {
    @Test func compareClosingLineWithoutRemovingHeldHarmony() throws {
        var scene = Scene(id: "s", duration: 12)
        let file = Stereo(
            l: Array(repeating: 0.2, count: Int(3 * Stereo.rate)), r: Array(repeating: 0.1, count: Int(3 * Stereo.rate))
        )
        var bed = AudioRef(src: "room.wav")
        bed.role = "music"
        bed.id = "bed"
        bed.offset = 7
        var line = bed
        line.id = "answer"
        line.offset = 9.5
        line.phrase = SoundPhrase(voice: "piano", notes: [[0, 50, -12], [0.7, 52, -13]])
        var chord = line
        chord.id = "chord"
        chord.phrase = SoundPhrase(voice: "felt", notes: [[0, 48, -12], [0.01, 52, -13]])
        scene.sounds = [bed, line, chord]
        let stems = scene.sounds!.compactMap { SceneMix.stem($0, file: file, duration: scene.duration) }
        let hint = try #require(MCPServer.endingComparison(scene, stems: stems, canListen: true))
        #expect(hint.contains("start:5, duration:7"))
        #expect(hint.contains("omit:[\"answer\"]"))
        let offline = try #require(MCPServer.endingComparison(scene, stems: stems, canListen: false))
        #expect(!offline.contains("audio_listen"))
        #expect(MCPServer.endingComparison(scene, stems: [stems[0], stems[2]], canListen: true) == nil)
        #expect(MCPServer.endingComparison(scene, stems: [stems[1]], canListen: true) == nil)
        var leadIn = line
        leadIn.offset = 8.5
        leadIn.phrase = SoundPhrase(voice: "piano", bpm: 120, notes: [[2, 50, -12], [3.4, 52, -13]])
        let delayed = try #require(SceneMix.stem(leadIn, file: file, duration: scene.duration))
        #expect(MCPServer.endingComparison(scene, stems: [stems[0], delayed], canListen: true) == hint)
        var climax = line
        climax.length = 1.25
        let brief = try #require(SceneMix.stem(climax, file: file, duration: scene.duration))
        #expect(MCPServer.endingComparison(scene, stems: [stems[0], brief], canListen: true) == nil)
        var reference = stems[1]
        reference.isReference = true
        #expect(MCPServer.endingComparison(scene, stems: [stems[0], reference], canListen: true) == nil)
        var silent = stems[0]
        silent.audio = Stereo(count: file.count)
        #expect(MCPServer.endingComparison(scene, stems: [silent, stems[1]], canListen: true) == nil)
        let copy = try MCPServer.auditionScene(scene, omitting: ["answer"])
        #expect(copy.sounds == [bed, chord])
        #expect(scene.sounds == [bed, line, chord])
    }

    @Test func capabilityFollowsSelectedModel() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let json = """
            {"models":[{"slug":"a","input_modalities":["text","audio"]},
                       {"slug":"b","input_modalities":["text","image"]},{"slug":"c"}]}
            """
        try Data(json.utf8).write(to: file)
        let options = CodexModelCatalog.parseModelsCache(at: file)
        func enabled(_ model: String, current: String? = "a", resume: String? = nil) -> Bool {
            let backend = CodexChatBackend(
                executable: file, model: model, projectPath: "/example", serverCommand: "arclight", session: resume,
                catalog: .init(current: current, models: options))
            return backend.arguments(resume: resume).contains { $0.contains("--audio-input") }
        }
        #expect(enabled("a", current: "b"))
        #expect(enabled(""))
        #expect(!enabled("", current: nil))
        #expect(!enabled("b", resume: "session"))
        #expect(!enabled("c"))
        #expect(!enabled("unknown"))
        let plain = MCPServer(projectPath: nil, chat: true)
        #expect(!plain.tools.contains { $0.name == "audio_listen" })
        for name in ["audio_analyze", "mix_check", "audio_audit", "sound_search"] {
            #expect(plain.tools.contains { $0.name == name })
        }
    }

    @Test func onlyBoundedWAVsReachTheChat() throws {
        let server = MCPServer(projectPath: nil, chat: true, audioInput: true)
        let tool = try #require(server.tools.first { $0.name == "audio_listen" })
        let result = try tool.run(["take": "foley-cream", "duration": 0.1])
        let block = try #require(result.last)
        #expect(block["type"] == "audio" && block["mimeType"] == "audio/wav")
        let bytes = try #require(block["data"]?.string.flatMap { Data(base64Encoded: $0) })
        #expect(bytes.prefix(4) == Data("RIFF".utf8))
        let chunk = try #require(bytes.range(of: Data("data".utf8)))
        #expect(bytes.count - chunk.upperBound - 4 == 1600 * 2)
        let invalid: [[String: JSONValue]] = [
            ["take": "../private"], ["take": "foley-cream", "scene": "s"], ["take": "foley-cream", "start": -1],
            ["take": "foley-cream", "duration": 16], ["take": "foley-cream", "duration": true],
            ["scene": "s", "scope": "other"], ["take": "foley-cream", "scope": false],
        ]
        for request in invalid {
            #expect(throws: ToolError.self) { try tool.run(request) }
        }
    }

    @Test func privateTracksNeedConsentAndCannotMasqueradeAsFoley() async throws {
        try await offPool {
            let project = try TempProject("listen", scenes: [Scene(id: "s", duration: 1)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let tool = try #require(server.tools.first { $0.name == "audio_listen" })
            let importer = try #require(server.tools.first { $0.name == "sound_import" })
            _ = try importer.run(["sound": "foley-pad", "scene": "s", "at": 0, "id": "tap"])
            let store = try #require(server.store)
            let standard = try tool.run(["scene": "s"])
            let wav = try #require(standard.last?["data"]?.string)
            var scene = try store.scene("s")
            let src = try #require(scene.sound("tap")?.src)
            let privateFile = store.assetsURL.appendingPathComponent("guide.wav")
            let samples = (0..<12000).map { Float(sin(Double($0) * 0.1) * 0.03) }
            try AudioFiles.writeWAV(samples, sampleRate: Stereo.rate, to: privateFile)
            scene.audio = AudioRef(src: "guide.wav")
            scene.audio?.role = "voice"
            try store.save(scene: scene)
            #expect(throws: ToolError.self) { try tool.run(["scene": "s"]) }
            let solo = try tool.run(["scene": "s", "scope": "foley"])
            #expect(solo.last?["data"]?.string == wav)
            server.authorization.approve = { $0.capability == .audioReview && $0.operation.contains("current chat") }
            let approved = try tool.run(["scene": "s"])
            #expect(approved.last?["data"]?.string != wav)
            server.authorization.approve = { _ in false }
            #expect(throws: ToolError.self) { try tool.run(["scene": "s"]) }
            scene.audio = nil
            try store.save(scene: scene)
            var forged = try Data(contentsOf: store.assetsURL.appendingPathComponent(src))
            forged[forged.count - 1] ^= 1
            try forged.write(to: store.assetsURL.appendingPathComponent(src), options: .atomic)
            #expect(throws: ToolError.self) { try tool.run(["scene": "s"]) }
            #expect(throws: ToolError.self) { try tool.run(["scene": "s", "scope": "foley"]) }
        }
    }
}
