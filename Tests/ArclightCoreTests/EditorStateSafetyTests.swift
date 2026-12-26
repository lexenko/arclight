import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized, .requiresMetal) struct EditorStateSafetyTests {
    private func scene(_ id: String) -> Scene {
        var s = Scene(id: id, duration: 4)
        s.nodes = [Node(id: "photo", type: "image", props: ["src": .value(.string("\(id).png"))])]
        return s
    }

    private func page(_ id: String) -> Thumbnail {
        Thumbnail(
            id: id, artboards: [Artboard(id: "a", nodes: scene("a").nodes), Artboard(id: "b")],
            theme: .detached(["accent": "#FF0000"]))
    }

    @Test(arguments: ["scene-1", "other"])
    func openingDraftOnlyProjectPreservesIndexSceneAndHistory(id: String) throws {
        var draft = Scene(id: id, duration: 17)
        draft.draft = true
        let tp = try TempProject(scenes: [draft])
        defer { tp.remove() }
        let index = tp.url.appendingPathComponent("project.json")
        let file = tp.url.appendingPathComponent("scenes/\(id).json")
        let priorIndex = try Data(contentsOf: index), priorScene = try Data(contentsOf: file)
        let doc = try EditorDocument(url: tp.url)
        #expect(doc.isEmptyWorkspace)
        #expect(doc.saveNow() == .unchanged)
        #expect(try Data(contentsOf: index) == priorIndex)
        #expect(try Data(contentsOf: file) == priorScene)
        #expect(doc.store.history(id).map(\.rev) == [1])
        doc.newScene()
        #expect(doc.target != .none && doc.scene.id != id)
        #expect(try Data(contentsOf: file) == priorScene)
    }

    @Test func externalSceneChangeInvalidatesRedoAndReconcilesView() throws {
        let (doc, tp) = try makeDoc(scene: scene("a"))
        defer { tp.remove() }
        doc.edit { $0.duration = 8 }
        #expect(doc.saveNow() == .saved)
        doc.undoLatest()
        #expect(doc.saveNow() == .saved)
        #expect(doc.canRedo)
        doc.selection = "photo"; doc.multiSelection = ["photo"]; doc.soloIds = ["photo"]
        doc.time = 3; doc.workArea = 1...3
        let other = try ProjectStore(url: tp.url)
        var s = try other.scene("a")
        s.name = "Agent"; s.duration = 2; s.nodes = []
        doc.beginGesture()
        try other.save(scene: s)
        doc.poll()
        #expect(doc.canRedo && doc.scene.name == nil)
        doc.endGesture()
        doc.poll()
        #expect(!doc.canRedo && doc.scene.name == "Agent")
        #expect(doc.time == 2 && doc.workArea == 1...2)
        #expect(doc.selection == nil && doc.multiSelection.isEmpty && doc.soloIds.isEmpty)
        doc.redoLatest()
        #expect(doc.saveNow() == .unchanged)
        #expect(try ProjectStore(url: tp.url).scene("a").name == "Agent")
        doc.undoLatest()
        #expect(doc.scene.node("photo") != nil && doc.scene.name == nil)
    }

    @Test func externalHistoryIsBounded() throws {
        let (doc, tp) = try makeDoc(scene: scene("a"))
        defer { tp.remove() }
        var s = try tp.store.scene("a")
        for n in 1...205 {
            s.name = String(n)
            try tp.store.save(scene: s)
            doc.poll(force: true)
        }
        #expect(doc.scene.name == "205")
        #expect(doc.undoStack.count == 200)
        #expect(doc.undoStack.first?.value.name == "5")
    }

    @Test func redoSurvivesOtherArtboardChangesOnly() throws {
        let tp = try TempProject()
        defer { tp.remove() }
        try tp.store.save(thumbnail: page("p"))
        let doc = try EditorDocument(url: tp.url)
        doc.edit { $0.name = "local" }
        doc.undo()
        doc.saveNow()
        var p = try tp.store.thumbnail("p")
        p.artboards[1].name = "other"
        try tp.store.save(thumbnail: p)
        doc.poll()
        #expect(doc.canRedo && !doc.canUndo)
        p.artboards[0].name = "agent"
        try tp.store.save(thumbnail: p)
        doc.poll()
        #expect(!doc.canRedo && doc.scene.name == "agent")
        doc.undo()
        #expect(doc.saveNow() == .saved)
        let disk = try ProjectStore(url: tp.url).thumbnail("p")
        #expect(disk.artboards[0].name == nil && disk.artboards[1].name == "other")
    }

    @Test func paletteHistoryStaysWithEachOwnerAndPreservesPartialOverrides() throws {
        let tp = try TempProject(scenes: [scene("a")])
        defer { tp.remove() }
        try tp.store.save(thumbnail: page("one"))
        try tp.store.save(thumbnail: page("two"))
        let doc = try EditorDocument(url: tp.url)
        let project = doc.project.theme
        doc.setWorkspace(.thumbnail)
        doc.setThemeToken("accent", "#00FF00")
        doc.setWorkspace(.motion)
        #expect(!doc.canUndoTheme)
        doc.undoLatest()
        #expect(try ProjectStore(url: tp.url).project.theme == project)
        doc.setThemeToken("accent", "#AAAAAA")
        doc.setWorkspace(.thumbnail)
        doc.open(thumbnail: "two")
        #expect(!doc.canUndoTheme)
        doc.setThemeToken("accent", "#0000FF")
        doc.open(thumbnail: "one")
        #expect(doc.undoTheme())
        let disk = try ProjectStore(url: tp.url)
        #expect(disk.project.theme["accent"] == "#AAAAAA")
        #expect(try disk.thumbnail("one").theme == .detached(["accent": "#FF0000"]))
        #expect(try disk.thumbnail("two").theme == .detached(["accent": "#0000FF"]))
        doc.relinkTheme()
        #expect(!doc.canRedoTheme)
        doc.detachTheme()
        #expect(!doc.canUndoTheme && !doc.canRedoTheme)
        doc.setWorkspace(.motion)
        #expect(doc.undoTheme())
        #expect(try ProjectStore(url: tp.url).project.theme == project)
    }

    @Test func undoOrderSurvivesArtboardAndThemeSaves() throws {
        let tp = try TempProject()
        defer { tp.remove() }
        try tp.store.save(thumbnail: page("one"))
        let doc = try EditorDocument(url: tp.url)
        doc.edit { $0.name = "first" }
        doc.setThemeToken("accent", "#00FF00")
        doc.edit { $0.name = "second" }
        doc.saveNow()
        doc.undoLatest()
        #expect(doc.scene.name == "first" && doc.project.theme["accent"] == "#00FF00")
        doc.undoLatest()
        #expect(doc.scene.name == "first" && doc.project.theme["accent"] == "#FF0000")
        doc.undoLatest()
        #expect(doc.scene.name == nil)
        doc.redoLatest(); doc.redoLatest(); doc.redoLatest()
        #expect(doc.scene.name == "second" && doc.project.theme["accent"] == "#00FF00")
    }

    @Test func failedThemeUndoKeepsCursorAndReloadInvalidatesStalePalette() throws {
        let tp = try TempProject()
        defer { tp.remove() }
        try tp.store.save(thumbnail: page("p"))
        let doc = try EditorDocument(url: tp.url)
        doc.setThemeToken("accent", "#00FF00")
        let other = try ProjectStore(url: tp.url)
        var p = try other.thumbnail("p")
        p.theme = .detached(["accent": "#111111"])
        try other.save(thumbnail: p)
        #expect(!doc.undoTheme())
        #expect(doc.canUndoTheme && !doc.canRedoTheme)
        #expect(doc.toast != "Theme change undone")
        doc.poll()
        #expect(!doc.canUndoTheme && !doc.canRedoTheme)
        #expect(doc.project.theme["accent"] == "#111111")
        #expect(try ProjectStore(url: tp.url).thumbnail("p").theme == p.theme)
    }

    private func cutout(_ doc: EditorDocument) throws -> Task<Void, Never> {
        doc.selection = "photo"
        doc.runImageAI("Cutout") { _, _, store in
            let asset = "cutout.png"
            try Data([1]).write(to: store.assetsURL.appendingPathComponent(asset))
            return ImageAI.Result(
                asset: asset, ops: [["op": "set", "id": "photo", "src": .string(asset)]],
                summary: "done", layer: "photo")
        }
        return try #require(doc.assetTask)
    }

    @Test(arguments: ["switch", "source", "delete", "replaceFile", "overwrite", "external", "unchanged"])
    func delayedImageOnlyAppliesToOriginalInput(change: String) async throws {
        let tp = try TempProject(scenes: [scene("a"), scene("b")])
        defer { tp.remove() }
        let doc = try EditorDocument(url: tp.url)
        let source = doc.assets.appendingPathComponent("a.png")
        try Data([1]).write(to: source)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        let task = try cutout(doc)
        switch change {
        case "switch": doc.open(scene: "b"); doc.selection = "photo"
        case "source": doc.setRaw("photo", "src", .value("new.png")); doc.saveNow()
        case "delete": doc.edit { $0.nodes = [] }; doc.saveNow()
        case "replaceFile": try Data([2, 3]).write(to: source, options: .atomic)
        case "overwrite":
            let handle = try FileHandle(forWritingTo: source)
            try handle.write(contentsOf: Data([2]))
            try handle.close()
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        case "external":
            var s = try tp.store.scene("a")
            s.nodes[0].props["src"] = .value("external.png")
            try tp.store.save(scene: s)
        default: break
        }
        await task.value
        #expect(doc.busy == nil && doc.assetTask == nil)
        let disk = try ProjectStore(url: tp.url)
        #expect(try disk.scene("b").node("photo")?.props["src"] == .value("b.png"))
        let expected: Prop? =
            switch change {
            case "unchanged": .value("cutout.png")
            case "source": .value("new.png")
            case "external": .value("external.png")
            case "delete": nil
            default: .value("a.png")
            }
        #expect(try disk.scene("a").node("photo")?.props["src"] == expected)
        #expect(FileManager.default.fileExists(atPath: doc.assets.appendingPathComponent("cutout.png").path))
        if change == "switch" { #expect(doc.target == .scene("b")) }
    }

    @Test func cancelledJobFinishingAfterItsReplacementCannotApply() async throws {
        let (doc, tp) = try makeDoc(scene: scene("a"))
        defer { tp.remove() }
        let gate = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        doc.selection = "photo"
        doc.runImageAI("First") { _, _, store in
            defer { gate.continuation.finish() }
            try Data([1]).write(to: store.assetsURL.appendingPathComponent("first.png"))
            await withCheckedContinuation { token in gate.continuation.yield(token) }
            return ImageAI.Result(
                asset: "first.png", ops: [["op": "set", "id": "photo", "src": "first.png"]],
                summary: "first", layer: "photo")
        }
        let first = try #require(doc.assetTask)
        var iterator = gate.stream.makeAsyncIterator()
        let token = await iterator.next()
        let release = try #require(token)
        doc.cancelAssetJob()
        do {
            defer { release.resume() }
            let second = try cutout(doc)
            await second.value
        }
        await first.value
        #expect(doc.toast == "Done")
        #expect(FileManager.default.fileExists(atPath: doc.assets.appendingPathComponent("first.png").path))
        #expect(try ProjectStore(url: tp.url).scene("a").node("photo")?.props["src"] == .value("cutout.png"))
    }

    @Test func invalidImageOperationsDoNotSelectOrReportSuccess() async throws {
        let (doc, tp) = try makeDoc(scene: scene("a"))
        defer { tp.remove() }
        doc.runImageAI("Simulated") { _, _, _ in
            ImageAI.Result(asset: "x", ops: [["op": "unknown"]], summary: "success", layer: "missing")
        }
        let task = try #require(doc.assetTask)
        await task.value
        #expect(doc.toast?.contains("unknown") == true)
        #expect(doc.selection == nil && !doc.canUndo)
    }

    @Test func referenceImportDoesNotOverwriteANewerList() async throws {
        let tp = try TempProject()
        defer { tp.remove() }
        try tp.store.save(thumbnail: page("p"))
        let doc = try EditorDocument(url: tp.url)
        let file = tp.url.appendingPathComponent("ref.png")
        try Data([1]).write(to: file)
        doc.addReference(file.path)
        let task = try #require(doc.assetTask)
        var p = try tp.store.thumbnail("p")
        p.references = ["agent.png"]
        try tp.store.save(thumbnail: p)
        await task.value
        #expect(try ProjectStore(url: tp.url).thumbnail("p").references == ["agent.png"])
        #expect(FileManager.default.fileExists(atPath: doc.assets.appendingPathComponent("ref.png").path))
    }
}
