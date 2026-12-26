import Foundation
import Testing

@testable import ArclightCore

struct SoundtrackPromotionTests {
    private func clip(_ id: String) -> AudioRef {
        var clip = AudioRef(src: id + ".wav")
        clip.id = id
        clip.role = "sfx"
        return clip
    }

    private func project() throws -> TempProject {
        var a = Scene(id: "a", duration: 2)
        var b = Scene(id: "b", duration: 1)
        a.sounds = [clip("carry"), clip("stay")]
        b.sounds = [clip("lead")]
        return try TempProject("promote", scenes: [a, b])
    }

    @discardableResult private func promote(_ store: ProjectStore) throws -> [Scene] {
        try store.updateSoundtrack(
            [clip("carry"), clip("lead")], removing: ["b": ["lead"], "a": ["carry"]],
            source: .ai, validate: { _ in })
    }

    @Test func concurrentProjectChangePreservesTheLocalSounds() throws {
        let temp = try project()
        defer { temp.remove() }
        let writer = try ProjectStore(url: temp.url)
        let before = temp.store.scenes
        var changed = writer.project
        changed.soundtrack = [clip("other")]
        try writer.update(project: changed)
        #expect(throws: ModelError.self) { try promote(temp.store) }
        let after = try ProjectStore(url: temp.url)
        #expect(after.project == changed)
        #expect(after.scenes == before)
        #expect(temp.store.scenes == before)
    }

    @Test func concurrentChangeInLaterSceneBlocksTheEntireMove() throws {
        let temp = try project()
        defer { temp.remove() }
        let writer = try ProjectStore(url: temp.url)
        var b = try writer.scene("b")
        b.duration += 0.5
        let winner = try writer.save(scene: b)
        let before = try writer.scene("a")
        #expect(throws: ModelError.self) { try promote(temp.store) }
        let after = try ProjectStore(url: temp.url)
        #expect(try after.scene("a") == before)
        #expect(try after.scene("b") == winner)
        #expect(after.project.soundtrack == nil)
        #expect(after.history("a").map(\.rev) == [before.rev])
    }

    @Test func snapshotConflictInLaterSceneRestoresOriginalFilesAndCache() throws {
        let temp = try project()
        defer { temp.remove() }
        let store = temp.store
        let before = store.scenes
        let file = store.scenesURL.appendingPathComponent("a.json")
        let original = try Data(contentsOf: file)
        let revision = try store.scene("a").rev
        let collision = store.historyFile("b", try store.scene("b").rev + 1)
        let other = Data("user snapshot".utf8)
        try other.write(to: collision, options: .withoutOverwriting)
        #expect(throws: ModelError.self) { try promote(store) }
        #expect(try Data(contentsOf: file) == original)
        #expect(try Data(contentsOf: collision) == other)
        #expect(store.snapshot("a", rev: revision + 1) == nil)
        #expect(store.history("a").map(\.rev) == [revision])
        #expect(store.scenes == before)
        let after = try ProjectStore(url: temp.url)
        #expect(after.project.soundtrack == nil)
        #expect(after.scenes == before)
        try FileManager.default.removeItem(at: collision)
        let promoted = try promote(store)
        #expect(promoted.map(\.id) == ["a", "b"])
        #expect(promoted.first?.sounds?.map(\.id) == ["stay"])
        #expect(promoted.last?.sounds?.isEmpty != false)
        #expect(store.history("a").map(\.rev) == [revision, revision + 1])
        #expect(store.history("a").last?.summary == "promote carry to soundtrack")
        try after.reload()
        #expect(after.scenes == store.scenes)
        #expect(after.project.soundtrack?.map(\.id) == ["carry", "lead"])
    }
}
