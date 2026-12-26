import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct StudioLibraryTests {
    @Test func localFilters() throws {
        let items = StudioLibraryCatalog.items(query: " SHOE  soft ", family: "footsteps")
        #expect(items.contains { $0.id == "foley-sole-1" })
        #expect(items.allSatisfy { SoundLibrary.family(of: $0.id) == "footsteps" })
        #expect(StudioLibraryCatalog.items(query: "motion-settle", family: "water").isEmpty)
        #expect(StudioLibraryCatalog.items(query: "motion-settle", family: "").map(\.id) == ["motion-settle"])
        #expect(StudioLibraryCatalog.items(query: "", family: "") == SoundLibrary.localItems)
        #expect(SoundLibrary.localItems.allSatisfy { StudioLibraryCatalog.file($0) != nil })
        var missing = try #require(items.first)
        missing.fileURL = "https://example.invalid/take.wav"
        #expect(StudioLibraryCatalog.file(missing) == nil)
    }

    @MainActor @Test func repeatedAddPreservesAssetsAndCreditsAcrossUndo() throws {
        let box = try TempProject(scenes: [Scene(id: "test", duration: 6)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        let item = try #require(SoundLibrary.localItems.first { $0.id == "foley-rain" })
        doc.time = 1.25
        StudioLibraryCatalog.add(item.id, to: doc)
        let first = try #require(doc.scene.sounds?.first)
        #expect(first.offset == 1.25)
        #expect(first.role == "ambience")
        #expect(doc.selectedSound == first.id)
        doc.time = 2
        StudioLibraryCatalog.add(item.id, to: doc)
        let second = try #require(doc.scene.sounds?.last)
        #expect(first.src != second.src)
        #expect(first.id != second.id)
        #expect(second.offset == 2)
        #expect(doc.selectedSound == second.id)
        doc.undo()
        #expect(doc.scene.sounds == [first])
        let credits = try String(contentsOf: doc.assets.appendingPathComponent("CREDITS.md"), encoding: .utf8)
        let source = try Data(contentsOf: #require(StudioLibraryCatalog.file(item)))
        for ref in [first, second] {
            #expect(credits.contains("- \(ref.src): \(item.credit)\n"))
            #expect(try Data(contentsOf: doc.assets.appendingPathComponent(ref.src)) == source)
        }
        doc.redo()
        #expect(doc.scene.sounds == [first, second])
    }

    @MainActor @Test func backgroundPreparationDoesNotMasqueradeAsPlayback() throws {
        let box = try TempProject(scenes: [Scene(id: "test", duration: 3)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.preparingAudio = true
        #expect(StudioLibraryCatalog.placementHint(doc) == nil)
        doc.playing = true
        defer { doc.playing = false }
        #expect(StudioLibraryCatalog.placementHint(doc) != nil)
        StudioLibraryCatalog.add("motion-settle", to: doc)
        #expect(!doc.canUndo)
    }

    @MainActor @Test func blockedOrUnknownAddDoesNotWrite() throws {
        let box = try TempProject(scenes: [Scene(id: "test", duration: 3)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        let before = try FileManager.default.contentsOfDirectory(atPath: doc.assets.path)
        StudioLibraryCatalog.add("keys", to: doc)
        doc.time = 3
        StudioLibraryCatalog.add("motion-settle", to: doc)
        #expect(!doc.canUndo)
        #expect(try FileManager.default.contentsOfDirectory(atPath: doc.assets.path) == before)
    }

    @Test func switchStopAndLevelArePreviewOnly() throws {
        final class Player: StudioLibraryPlayback {
            var level: Float = 0.35
            var current: URL?
            var callbacks: [(Result<Void, Error>) -> Void] = []
            func start(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) throws {
                #expect(current == nil)
                current = url
                callbacks.append(completion)
            }
            func stop() { current = nil }
        }
        let player = Player()
        let audition = StudioLibraryAudition(player: player)
        let files = SoundLibrary.localItems.prefix(2).compactMap(StudioLibraryCatalog.file)
        try #require(files.count == 2)
        audition.preview.toggle(files[0])
        audition.level = 0.15
        #expect(player.level == 0.15)
        audition.preview.toggle(files[1])
        player.callbacks[0](.success(()))
        #expect(audition.preview.isPlaying(files[1]))
        audition.preview.toggle(files[1])
        #expect(player.current == nil)
        audition.preview.toggle(files[0])
        audition.preview.stop()
        #expect(player.current == nil)
        #expect(audition.preview.playingURL == nil)
    }
}
