import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension GestureMorphTests {
    // MARK: - sound_morph tool

    @Test func soundMorphPrintsThreePartsWithSharedMotifID() throws {
        let scene = Scene(id: "study", duration: 6)
        let project = try TempProject("morph", scenes: [scene])
        defer { project.remove() }
        let take = source()
        try SceneMix.write(take, to: project.store.assetsURL.appendingPathComponent("stroke.wav"))
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let tool = try #require(server.tools.first { $0.name == "sound_morph" })
        let args: [String: JSONValue] = [
            "scene": "study", "id": "chalk", "src": "stroke.wav", "contact": 0.08, "at": 0.5,
            "contacts": [0.1, 0.35, 0.6], "beats": [0.15, 0.4, 0.65], "lambda": 0.75, "omitBeat": 2,
            "midi": [57, 60, 64], "t60": 0.7, "duration": 1.5, "role": "music",
        ]
        let result = try tool.run(args)
        let summary = result.compactMap { $0["text"]?.string }.joined(separator: "\n")
        #expect(summary.contains("motif chalk") && summary.contains("omitted beat 2"))
        let saved = try ProjectStore(url: project.url).scene("study")
        let ids = ["chalk-transient", "chalk-rub", "chalk-harmony"]
        for (i, id) in ids.enumerated() {
            let clip = try #require(saved.sound(id))
            #expect(clip.offset == 0.5 && clip.role == "music")
            #expect(clip.src.hasPrefix("chalk-"))
            #expect(
                FileManager.default.fileExists(atPath: project.store.assetsURL.appendingPathComponent(clip.src).path))
            let audio = try Stereo.read(project.store.assetsURL.appendingPathComponent(clip.src))
            #expect(abs(audio.duration - 1.5) < 0.01)
            #expect(audio.peak > 0.1)
            #expect(summary.contains("\(id) = \(clip.src)"))
            if i == 0 { #expect(clip.src.contains("chalk-transient")) }
        }
        // A fresh call with the same motif needs replace:true; unrelated sounds survive.
        #expect(throws: (any Error).self) { try tool.run(args) }
        var replaced = args
        replaced["replace"] = true
        replaced["lambda"] = 1
        _ = try tool.run(replaced)
        let after = try ProjectStore(url: project.url).scene("study")
        #expect(after.sounds?.count == 3)
        #expect(after.sound("chalk-rub")?.src != saved.sound("chalk-rub")?.src)
        #expect(throws: (any Error).self) {
            try tool.run([
                "scene": "study", "id": "bad id!", "src": "stroke.wav", "contacts": [0.1], "beats": [0.2], "midi": [60],
            ])
        }
        #expect(throws: (any Error).self) {
            try tool.run(["id": "fresh", "contacts": [0.1], "beats": [0.2], "midi": [60], "src": "missing.wav"])
        }
        // Local Foley catalog takes work without a project asset.
        let local = try tool.run([
            "id": "pencil", "take": "foley-pencil", "contacts": [0.1, 0.3], "beats": [0.2, 0.4], "midi": [60],
            "duration": 0.8, "place": false,
        ])
        let localText = local.compactMap { $0["text"]?.string }.joined()
        #expect(localText.contains("not placed"))
    }
}
