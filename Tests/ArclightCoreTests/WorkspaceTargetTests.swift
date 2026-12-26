import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized, .requiresMetal)
struct WorkspaceTargetTests {
    @Test func returningToAnArtboardUsesItsLatestPageRevisionBeforeTheNextEdit() throws {
        let project = try TempProject(scenes: [Scene(id: "one"), Scene(id: "two")])
        defer { project.remove() }
        let page = Thumbnail(id: "board", artboards: [Artboard(id: "a"), Artboard(id: "b")])
        try project.store.save(thumbnail: page)
        let doc = try EditorDocument(url: project.url)
        doc.open(scene: "two")
        doc.setWorkspace(.thumbnail)
        doc.open(thumbnail: "board", artboard: "b")
        doc.setWorkspace(.motion)
        #expect(doc.target == .scene("two"))
        var revised = try project.store.thumbnail("board")
        revised.artboards[1].name = "New title"
        let next = try project.store.save(thumbnail: revised, expectedRev: revised.rev)
        doc.poll(force: true)
        doc.setWorkspace(.thumbnail)
        #expect(doc.target == .artboard(thumbnail: "board", artboard: "b"))
        #expect(doc.scene.name == "New title")
        #expect(doc.syncedScene == doc.scene)
        #expect(doc.baseRev == next.rev && doc.scene.rev == next.rev)
        doc.edit(grow: false) { $0.background = .value("#123456") }
        #expect(doc.saveNow().succeeded)
        let latest = try ProjectStore(url: project.url).thumbnail("board")
        #expect(latest.rev == next.rev + 1)
        #expect(latest.artboards[0] == next.artboards[0])
        #expect(latest.artboards[1].background == .value("#123456"))
    }

    @Test func removedRememberedTargetFallsBackToTheFirstActiveRecordOrAnEmptyWorkspace() throws {
        let project = try TempProject(scenes: [Scene(id: "first"), Scene(id: "last")])
        defer { project.remove() }
        try project.store.save(thumbnail: Thumbnail(id: "cover", artboards: [Artboard(id: "a"), Artboard(id: "b")]))
        let doc = try EditorDocument(url: project.url)
        doc.open(scene: "last")
        doc.setWorkspace(.thumbnail)
        doc.open(thumbnail: "cover", artboard: "b")
        try project.store.deleteScene("last")
        doc.poll(force: true)
        doc.setWorkspace(.motion)
        #expect(doc.target == .scene("first"))
        var page = try project.store.thumbnail("cover")
        page.artboards.removeLast()
        try project.store.save(thumbnail: page, expectedRev: page.rev)
        doc.poll(force: true)
        doc.setWorkspace(.thumbnail)
        #expect(doc.target == .artboard(thumbnail: "cover", artboard: "a"))
        doc.deleteThumbnail("cover")
        #expect(doc.isEmptyWorkspace && doc.scene.rev == 0 && doc.baseRev == 0)
        #expect(doc.scene == doc.syncedScene)
        try project.store.save(thumbnail: Thumbnail(id: "again", artboards: [Artboard(id: "one")]))
        doc.poll(force: true)
        #expect(doc.target == .artboard(thumbnail: "again", artboard: "one"))
        #expect(doc.baseRev == doc.scene.rev && doc.scene.rev > 0)
    }

    @Test func staleActivityLinksCannotOpenAnotherBoardOrChangeTheWorkspace() throws {
        let project = try TempProject(scenes: [Scene(id: "main")])
        defer { project.remove() }
        var board = Artboard(id: "existing")
        board.nodes = [Node(id: "title", type: "text")]
        try project.store.save(thumbnail: Thumbnail(id: "cover", artboards: [board]))
        let doc = try EditorDocument(url: project.url)
        for link in ["cover~missing", "~existing", "cover~", "cover~~existing", "missing"] {
            #expect(!doc.layerExists("title", in: link))
            #expect(!doc.open(sceneOrArtboard: link))
            #expect(doc.target == .scene("main") && doc.workspace == .motion)
        }
        let link = Artboard.sceneId(thumbnail: "cover", artboard: "existing")
        #expect(doc.layerExists("title", in: link))
        #expect(doc.open(sceneOrArtboard: link))
        #expect(doc.target == .artboard(thumbnail: "cover", artboard: "existing"))
        #expect(doc.workspace == .thumbnail)
    }

    @Test func automaticNamesSkipOccupiedNumbersForNewItemsAndCopies() throws {
        let project = try TempProject(scenes: [Scene(id: "scene-2")])
        defer { project.remove() }
        try project.store.save(thumbnail: Thumbnail(id: "thumbnail-2", artboards: [Artboard(id: "a")]))
        let doc = try EditorDocument(url: project.url)
        doc.newScene()
        #expect(doc.scene.id == "scene-3" && doc.scene.name == "Scene 3")
        doc.duplicateScene("scene-3")
        doc.duplicateScene("scene-3")
        #expect(doc.scene.id == "scene-3-3")
        doc.newThumbnail()
        #expect(doc.target.thumbnailId == "thumbnail-3" && doc.openThumbnail?.name == "Thumbnail 3")
        doc.duplicateThumbnail("thumbnail-3")
        doc.duplicateThumbnail("thumbnail-3")
        #expect(doc.target.thumbnailId == "thumbnail-3-3")
    }
}
