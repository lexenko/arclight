import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct StorageCoordinationTests {
    @Test func diskRevisionWinsAcrossStores() throws {
        let box = try TempProject(scenes: [Scene(id: "a", duration: 3)])
        defer { box.remove() }
        let other = try ProjectStore(url: box.url)
        var s = try other.scene("a")
        let rev = s.rev
        s.duration = 4
        try other.save(scene: s)
        s.duration = 5
        #expect(throws: ModelError.self) { try box.store.save(scene: s, expectedRev: rev) }
        #expect(throws: ModelError.self) { try box.store.save(scene: s) }
        #expect(throws: ModelError.self) { try box.store.deleteScene("a") }
        try box.store.save(scene: Scene(id: "b", duration: 1))
        try other.save(scene: Scene(id: "c", duration: 1))
        try box.store.reload()
        #expect(try box.store.scene("a").duration == 4)
        #expect(box.store.orderedScenes.map(\.id) == ["a", "b", "c"])
        #expect(box.store.history("a").map(\.rev).sorted() == [rev, rev + 1])
    }

    @Test func staleThumbnailCannotOverwriteOrResurrect() throws {
        let box = try TempProject()
        defer { box.remove() }
        let t = try box.store.save(thumbnail: Thumbnail(id: "t", artboards: [Artboard(id: "a")]))
        let other = try ProjectStore(url: box.url)
        try other.save(thumbnail: t)
        #expect(throws: ModelError.self) { try box.store.save(thumbnail: t) }
        try other.deleteThumbnail("t")
        #expect(throws: ModelError.self) { try box.store.save(thumbnail: t) }
    }

    @Test func sameRevisionExternalEditIsPreserved() throws {
        let box = try TempProject(scenes: [Scene(id: "a", duration: 3)])
        defer { box.remove() }
        let original = try box.store.scene("a")
        var external = original
        external.duration = 5
        try JSONEncoder().encode(external).write(to: box.url.appendingPathComponent("scenes/a.json"), options: .atomic)
        #expect(throws: ModelError.self) { try box.store.save(scene: original, expectedRev: original.rev) }
        try box.store.reload()
        #expect(try box.store.scene("a") == external)
    }

    @Test func editorImportsPreserveExistingAssets() throws {
        let box = try TempProject()
        defer { box.remove() }
        let src = box.url.appendingPathComponent("image.png")
        try Data([1]).write(to: src)
        let (_, first) = try LibraryModel.importFile(src, into: box.url)
        try Data([2]).write(to: src)
        let (_, second) = try LibraryModel.importFile(src, into: box.url)
        #expect(first != second)
        #expect(try Data(contentsOf: first) == Data([1]))
        #expect(try Data(contentsOf: second) == Data([2]))
    }

    @Test func failedReloadPreservesLastGoodState() throws {
        let box = try TempProject(scenes: [Scene(id: "a", duration: 3), Scene(id: "b", duration: 2)])
        defer { box.remove() }
        let file = box.url.appendingPathComponent("scenes/b.json")
        let good = try Data(contentsOf: file)
        let before = box.store.scenes
        let other = try ProjectStore(url: box.url)
        try other.save(scene: Scene(id: "c", duration: 1))
        try Data("{".utf8).write(to: file, options: .atomic)
        #expect(throws: (any Error).self) { try box.store.reload() }
        #expect(box.store.scenes == before)
        try good.write(to: file, options: .atomic)
        try box.store.reload()
        #expect(box.store.scenes.count == 3)
    }

    @Test func failedReplacementPreservesOriginal() throws {
        let box = try TempProject()
        defer { box.remove() }
        let src = box.url.appendingPathComponent("sample.txt")
        let dest = box.url.appendingPathComponent("assets/sample.txt")
        try Data("original".utf8).write(to: src)
        _ = try box.store.importAsset(from: src)
        try FileManager.default.removeItem(at: src)
        #expect(throws: (any Error).self) { try box.store.importAsset(from: src, replace: true) }
        try Data("new".utf8).write(to: src)
        #expect(try box.store.importAsset(from: src) != "sample.txt")
        #expect(try Data(contentsOf: dest) == Data("original".utf8))
        _ = try box.store.importAsset(from: src, replace: true)
        #expect(try Data(contentsOf: dest) == Data("new".utf8))
    }
}

extension EditorDocumentTests {
    @Test func reloadRetriesAfterMalformedScene() throws {
        let (doc, box) = try makeDoc(scene: Self.scene)
        defer { box.remove() }
        let file = box.url.appendingPathComponent("scenes/s.json")
        var fixed = doc.scene
        try Data("{".utf8).write(to: file, options: .atomic)
        doc.poll()
        #expect(doc.reloadFailure != nil && doc.scene == fixed)
        fixed.duration += 1
        try JSONEncoder().encode(fixed).write(to: file, options: .atomic)
        doc.poll()
        #expect(doc.reloadFailure == nil && doc.scene == fixed)
    }

    @Test func conflictingDraftSurvivesPollAndCanBeCopied() throws {
        let (doc, box) = try makeDoc(scene: Self.scene)
        defer { box.remove() }
        doc.set("title", "x", 200)
        var remote = try box.store.scene("s")
        remote.duration = 6
        try box.store.save(scene: remote)
        #expect(!doc.saveNow().succeeded)
        doc.open(scene: "s")
        doc.poll()
        #expect(doc.saveFailure != nil)
        #expect(doc.saveDraftCopy())
        try box.store.reload()
        #expect(try box.store.scene(doc.scene.id).node("title")?.props["x"] == .value(200))
        #expect(try box.store.scene("s").duration == 6)
        let recovery = doc.scene.id
        #expect(box.store.orderedScenes.map(\.id) == ["s"])
        #expect(box.store.draftScenes.map(\.id) == [recovery])
        let share = try CleanProject(project: box.url)
        #expect(!share.files.contains("scenes/\(recovery).json"))
        let reopened = try EditorDocument(url: box.url)
        #expect(reopened.recoveryDrafts.map(\.id) == [recovery])
        reopened.timelineUI.focused = true
        reopened.timelineUI.selectedKeys = [KeyRef(node: "title", prop: "opacity", t: 0)]
        reopened.open(scene: recovery)
        #expect(reopened.timelineUI.selectedKeys.isEmpty && !reopened.timelineUI.focused)
        reopened.includeRecoveryDraft(recovery)
        try box.store.reload()
        #expect(box.store.orderedScenes.map(\.id) == ["s", recovery])
        #expect(reopened.recoveryDrafts.isEmpty)
    }
}

extension StorageCoordinationTests {
    @Test func saveAfterSameRevisionExternalEditKeepsBothSnapshots() throws {
        let p = try TempProject(scenes: [Scene(id: "a", duration: 1)])
        defer { p.remove() }
        let original = try p.store.scene("a")
        var external = original
        external.name = "External"
        try JSONEncoder().encode(external).write(to: p.url.appendingPathComponent("scenes/a.json"), options: .atomic)
        try p.store.reload()
        var next = external
        next.name = "Edited"
        let saved = try p.store.save(scene: next, expectedRev: original.rev)
        let reopened = try ProjectStore(url: p.url)
        #expect(saved.rev == original.rev + 2)
        #expect(reopened.snapshot("a", rev: original.rev) == original)
        external.rev += 1
        #expect(reopened.snapshot("a", rev: external.rev) == external)
        #expect(try reopened.scene("a") == saved)
    }

    @Test func unsupportedProjectFormatCannotBeRewritten() throws {
        let p = try TempProject()
        defer { p.remove() }
        let index = p.url.appendingPathComponent("project.json")
        let bytes = Data(#"{"name":"newer","formatVersion":999,"futureMetadata":{"owner":"fixture"}}"#.utf8)
        try bytes.write(to: index, options: .atomic)
        #expect(throws: (any Error).self) { try p.store.reload() }
        #expect(throws: (any Error).self) { try p.store.update(project: Project(name: "New")) }
        #expect(try Data(contentsOf: index) == bytes)
    }
}
