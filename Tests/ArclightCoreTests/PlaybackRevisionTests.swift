import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@MainActor @Suite(.serialized)
struct PlaybackRevisionTests {
    /// Atomic saves may preserve the timestamp and duration of the original asset.
    private func install(_ file: URL, amplitude: Double) throws {
        try FileInstall.replace(file, fileExtension: "wav") { stage in
            try tone(stage) { _ in amplitude }
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: stage.path)
        }
    }

    @Test func monitorJoinedPlaybackAndPlacementNoticeSameSizeReplacement() throws {
        let project = try TempProject("audio-version")
        defer { project.remove() }
        let assets = project.store.assetsURL
        let wav = assets.appendingPathComponent("bed.wav")
        var bed = AudioRef(src: "bed.wav")
        bed.role = "music"
        var scene = Scene(id: "audition", duration: 2)
        scene.sounds = [bed]
        let server = MCPServer(projectPath: project.url.path)
        let timeline = project.store.project
        func monitor() -> AudioPlayback.Input { AudioPlayback.Input(scene, solo: nil, assets: assets) }
        func joined() -> ProjectMix.Key { ProjectMix.Key(scenes: [scene], project: timeline, assets: assets) }
        func level() throws -> Double {
            try #require(server.musicBaseline(in: scene, assets: assets, range: 0..<48000))
        }
        try install(wav, amplitude: 0.5)
        let initial = monitor(), key = joined(), loud = try level()
        #expect(initial == monitor() && key == joined())
        try install(wav, amplitude: 0.25)
        #expect(initial != monitor())
        #expect(key != joined())
        let quiet = try level()
        #expect(abs(loud - quiet - 6.02) < 0.1)
    }

    @Test(arguments: ["part.wav", "sample.wav"])
    func aReplacementDuringRenderLeavesTheCurrentClipAlone(changed: String) async throws {
        var ref = AudioRef(src: "part.wav")
        ref.id = "part"
        ref.role = "music"
        ref.phrase =
            changed == "sample.wav"
            ? SoundPhrase(sample: changed, slice: [0, 0, 0.5], notes: [[0.25, 0, -16]])
            : SoundPhrase(voice: "felt", notes: [[0.25, 61, -16, 0.5]])
        var scene = Scene(id: "take", duration: 3)
        scene.sounds = [ref]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        try install(doc.assets.appendingPathComponent(ref.src), amplitude: 0.5)
        let asset = doc.assets.appendingPathComponent(changed)
        if changed != ref.src { try install(asset, amplitude: 0.5) }
        doc.setSoundStudioActive(true)
        let placement = try #require(doc.soundStemLayout().placement(for: .sound(id: "part")))
        doc.openPerformance(placement)
        let names = try FileManager.default.contentsOfDirectory(atPath: doc.assets.path).sorted()
        let task = try #require(doc.editEvent(.duplicate(0), in: placement))
        // Stay on the main actor until the new asset is in place, before the edit can commit.
        try install(asset, amplitude: 0.25)
        await task.value
        #expect(doc.soundStudio.printing == nil)
        #expect(doc.scene.sound("part") == ref)
        #expect(try FileManager.default.contentsOfDirectory(atPath: doc.assets.path).sorted() == names)
        let retry = try #require(doc.editEvent(.duplicate(0), in: placement))
        await retry.value
        #expect(doc.scene.sound("part")?.phrase?.notes.count == 2)
    }
}
