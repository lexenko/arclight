import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct SoundSketchTests {
    @Test func onlyOptionalNoteColumnsMayBeEmpty() throws {
        let score = try MCPServer.performance([
            "voice": "wood", "notes": [[0, 0, -13, .null, .null], [1, 2, -15, .null, -0.4]],
        ])
        #expect(score.notes == [[0, 0, -13, 0, 0], [1, 2, -15, 0, -0.4]])
        #expect(throws: (any Error).self) {
            try MCPServer.performance(["voice": "wood", "notes": [[0, .null, -13]]])
        }
    }

    @Test func sketchesRejectAssetsAndOutOfBoundsInput() throws {
        let project = try TempProject("bounded", scenes: [Scene(id: "main", duration: 10)])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
        let sketch = try #require(server.tools.first { $0.name == "sound_sketch" })
        let part: JSONValue = ["voice": "harp", "notes": [[0.1, 60, -12]]]
        let args: [String: JSONValue] = ["scene": "main", "start": 1, "duration": 2, "a": [part], "b": [part]]
        for invalid: [String: JSONValue] in [
            ["start": -1], ["start": 9], ["duration": 0.1], ["duration": 7.1], ["a": []],
            ["a": [part, part, part, part, part]],
            ["b": [["voice": "harp", "sample": "private.wav", "notes": [[0, 60, -9]]]]],
            ["a": [["sample": "private.wav", "slice": [0, 0, 1], "notes": [[0, 0, -9]]]]],
            ["a": [["voice": "harp", "notes": [[2, 60, -9]]]]],
        ] {
            #expect(throws: (any Error).self) { try sketch.run(args.merging(invalid) { _, new in new }) }
        }
    }

    @Test(.requiresMetal) func sketchesCompareSamePictureWithoutSendingProjectAudioOrEditing() async throws {
        try await offPool {
            var scene = Scene(id: "main", duration: 4)
            scene.audio = AudioRef(src: "unreadable.wav")
            let project = try TempProject("sketch", scenes: [scene])
            defer { project.remove() }
            let original = try project.store.scene("main")
            let args: [String: JSONValue] = [
                "scene": "main", "start": 1, "duration": 2,
                "a": [["voice": "harp", "notes": [[0.1, 60, -8], [0.5, 69, -12]]]],
                "b": [["voice": "harp", "notes": [[0.1, 60, -32]]], ["voice": "harp", "notes": [[0.5, 69, -36]]]],
            ]
            for hearing in [false, true] {
                let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: hearing)
                let sketch = try #require(server.tools.first { $0.name == "sound_sketch" })
                let result = try sketch.run(args)
                #expect(result.contains { $0["type"] == "image" })
                #expect(server.lastMixAudition == nil)
                #expect(try project.store.scene("main") == original)
                let recordings = result.filter { $0["type"] == "audio" }
                if !hearing {
                    #expect(recordings.isEmpty)
                    #expect(result.first?["text"]?.string?.contains("Audio unavailable") == true)
                    continue
                }
                let data = try #require(recordings.first?["data"]?.string.flatMap { Data(base64Encoded: $0) })
                let chunk = try #require(data.range(of: Data("data".utf8)))
                let pcm = data.dropFirst(chunk.upperBound + 4)
                #expect(pcm.count == 136000)
                #expect(pcm.dropFirst(64200).prefix(7600).allSatisfy { $0 == 0 })
                func energy(_ samples: Data) -> Double {
                    samples.withUnsafeBytes { bytes in
                        bytes.bindMemory(to: Int16.self).reduce(0.0) { $0 + Double($1) * Double($1) }
                    }
                }
                let a = energy(pcm.prefix(64000))
                let b = energy(pcm.suffix(64000))
                #expect(a > 0 && abs(a / b - 1) < 0.02)
            }
        }
    }

    @Test(.requiresMetal) func temporaryComparisonRequiresConsentAndCannotVerifyTheMaster() async throws {
        try await offPool {
            let project = try TempProject("listen", scenes: [Scene(id: "main", duration: 8)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true, audioInput: true)
            let listen = try #require(server.tools.first { $0.name == "audio_listen" })
            let score = try #require(server.tools.first { $0.name == "sound_phrase" })
            _ = try score.run([
                "scene": "main",
                "parts": [
                    ["id": "main", "voice": "piano", "notes": [[1.1, 56, -11], [1.8, 67, -12]]],
                    ["id": "double", "voice": "wood", "notes": [[1.1, 0, -12], [1.7, 4, -12]]],
                ],
            ])
            let before = try project.store.scene("main")
            let args: [String: JSONValue] = [
                "scene": "main", "start": 1, "duration": 7, "compare": true, "omit": ["double"],
            ]
            var audioOnly = args
            audioOnly["picture"] = false
            #expect(throws: ToolError.self) { try listen.run(audioOnly) }
            #expect(throws: ToolError.self) { try listen.run(args) }
            let connection = server.listeningConnection
            server.authorization.approve = { request in
                request.capability == .audioReview
                    && request.listeningScope == .init(connection: connection, scene: "main")
                    && request.detail.contains("twice") && request.detail.contains("double")
            }
            for invalid: [String: JSONValue] in [
                ["scope": "foley"], ["duration": 7.5], ["omit": []], ["omit": ["absent"]], ["compare": "true"],
                ["picture": "false"], ["phrase": ["voice": "bass"]], ["take": "foley-pad"],
                ["windows": [[1, 1], [2, 1]]],
            ] {
                #expect(throws: ToolError.self) { try listen.run(args.merging(invalid) { _, new in new }) }
            }
            let output = try listen.run(args)
            let blind = try listen.run(audioOnly)
            #expect(blind.map { $0["type"]?.string } == ["text", "audio"])
            #expect(blind.last?["data"] == output.last?["data"])
            #expect(output.contains { $0["type"]?.string == "image" })
            #expect(output.first?["text"]?.string?.contains("B at 7.25s") == true)
            let data = try #require(output.last?["data"]?.string.flatMap { Data(base64Encoded: $0) })
            let chunk = try #require(data.range(of: Data("data".utf8)))
            #expect(data.count - chunk.upperBound - 4 == 456000)
            #expect(server.lastMixAudition == nil)
            #expect(try project.store.scene("main") == before)
        }
    }
}
