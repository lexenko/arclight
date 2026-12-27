import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension AudioListenTests {
    @Test func musicSoloUsesTheScoreBusAndNeverCertifiesAMix() async throws {
        try await offPool {
            let project = try TempProject("music", scenes: [Scene(id: "s", duration: 3)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let print = try #require(server.tools.first { $0.name == "sound_phrase" })
            let solo: [String: JSONValue] = ["scene": "s", "scope": "music", "duration": 1]
            let compare = solo.merging(["compare": true, "picture": false]) { _, new in new }
            _ = try print.run([
                "scene": "s", "parts": [["id": "clock", "voice": "wood", "notes": [[0.1, 0, -14]]]],
            ])
            #expect(throws: ToolError.self) { try listen.run(solo) }
            _ = try print.run([
                "scene": "s",
                "parts": [
                    ["id": "lead", "role": "music", "voice": "pizz", "notes": [[0, 54, -19, 0.37]]],
                    ["id": "fill", "role": "music", "voice": "flute", "notes": [[0.4, 73, -20, 0.2]]],
                ],
            ])
            #expect(throws: ToolError.self) { try listen.run(solo) }
            #expect(throws: ToolError.self) { try listen.run(compare) }
            #expect(server.lastMixAudition == nil)
            server.authorization.approve = { req in
                req.capability == .audioReview && req.detail.contains("Score stem") && req.detail.contains("0–1s")
            }
            let only = try listen.run(solo)
            #expect(only.first?["text"]?.string?.contains("Music alone") == true)
            try project.store.reload()
            let saved = try project.store.scene("s")
            let master = try AudioReviewPreparer.sceneMaster(saved, assets: project.store.assetsURL, soloRole: .music)
            let expected = try AudioReviewPreparer.excerpt(master, label: "Score", start: 0, duration: 1)
            #expect(only.last?["data"]?.string == expected.wav.base64EncodedString())
            let both = try listen.run(compare)
            #expect(both.first?["text"]?.string?.contains("A full mix, B music alone") == true)
            #expect(both.last?["type"] == "audio" && both.last?["data"] != only.last?["data"])
            #expect(server.lastMixAudition == nil)
            server.authorization.approve = { _ in true }
            for option: [String: JSONValue] in [
                ["start": 2], ["omit": ["clock"]], ["compare": true, "omit": ["clock"]],
                ["compare": true, "recast": ["id": "lead", "voice": "piano"]],
            ] {
                #expect(throws: ToolError.self) { try listen.run(solo.merging(option) { _, n in n }) }
            }
            let reel = try listen.run(["scene": "s", "scope": "music", "windows": [[0, 0.3], [0.4, 0.5]]])
            #expect(reel.last?["type"] == "audio" && server.lastMixAudition == nil)
            let mix = try listen.run(["scene": "s", "duration": 1])
            #expect(mix.last?["data"] != only.last?["data"])
            #expect(server.lastMixAudition?.rev == saved.rev)
            try project.store.reload()
            #expect(try project.store.scene("s").rev == saved.rev)
        }
    }

    @Test func musicSoloRequiresASceneAndRespectsMutedMusic() async throws {
        try await offPool {
            var scene = Scene(id: "s", duration: 1)
            scene.stemMix = ["music": SoundStemMix(mute: true)]
            let project = try TempProject("mute", scenes: [scene])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            server.authorization.approve = { _ in true }
            _ = try server.runTool(
                "sound_phrase",
                [
                    "scene": "s", "parts": [["id": "cue", "role": "music", "voice": "bass", "notes": [[0, 38, -20]]]],
                ])
            for request: [String: JSONValue] in [
                ["scene": "s", "scope": "music"], ["take": "foley-pad", "scope": "music"],
                ["phrase": ["voice": "cello", "notes": [[0, 45, -20]]], "scope": "music"],
            ] {
                #expect(throws: ToolError.self) { try server.runTool("audio_listen", request) }
            }
        }
    }
}
