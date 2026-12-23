import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct AudioListenTests {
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
