import AppKit
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

private func shape(_ id: String, x: Double, y: Double, w: Double = 100, h: Double = 50) -> Node {
    Node(
        id: id, type: "shape",
        props: [
            "shape": .value("rect"), "x": .value(.number(x)), "y": .value(.number(y)), "width": .value(.number(w)),
            "height": .value(.number(h)),
        ])
}

private func twoSceneDoc() throws -> (doc: EditorDocument, project: TempProject) {
    var a = ArclightCore.Scene(id: "a", duration: 4)
    a.nodes = [shape("r", x: 400, y: 300)]
    var b = ArclightCore.Scene(id: "b", duration: 4)
    b.nodes = [shape("s", x: 500, y: 300)]
    let p = try TempProject("ki-editor", scenes: [a, b])
    let doc = try EditorDocument(url: p.url)
    if doc.scene.id != "a" { doc.open(scene: "a") }
    return (doc, p)
}

@Suite(.serialized) struct EditorRegressionTests {

    @Test(.requiresMetal) func b5_deleteOpenSceneDropsItsUndoStack() throws {
        let (doc, p) = try twoSceneDoc()
        defer { p.remove() }
        doc.edit { $0.name = "renamed" }
        #expect(!doc.undoStack.isEmpty)
        doc.deleteScene("a")
        #expect(doc.scene.id == "b")
        let undoDepth = doc.undoStack.count
        doc.undo()
        doc.saveNow()
        let onDisk = try ProjectStore(url: p.url)
        #expect(doc.scene.id == "b")
        #expect(onDisk.scenes["a"] == nil)
        #expect(undoDepth == 0)
    }

    @Test(.requiresMetal) func b5_deleteOpenSceneResetsSceneState() throws {
        let (doc, p) = try twoSceneDoc()
        defer { p.remove() }
        doc.edit { $0.name = "renamed" }
        doc.undo()
        doc.time = 2
        doc.playing = true
        doc.selection = "r"
        doc.multiSelection = ["r"]
        doc.soloIds = ["r"]
        doc.workArea = 1...2
        doc.deleteScene("a")
        #expect(doc.scene.id == "b")
        #expect(doc.undoStack.isEmpty)
        #expect(doc.redoStack.isEmpty)
        #expect(doc.time == 0)
        #expect(!doc.playing)
        #expect(doc.selection == nil)
        #expect(doc.multiSelection.isEmpty)
        #expect(doc.soloIds.isEmpty)
        #expect(doc.workArea == nil)
    }

    @Test(.requiresMetal) func b5_openSceneDeletedOnDiskDropsItsHistory() throws {
        let (doc, p) = try twoSceneDoc()
        defer { p.remove() }
        doc.edit { $0.name = "renamed" }
        doc.saveNow()
        try ProjectStore(url: p.url).deleteScene("a")
        doc.poll()
        #expect(doc.scene.id == "b")
        #expect(doc.undoStack.isEmpty)
        doc.undo()
        doc.saveNow()
        #expect(try ProjectStore(url: p.url).scenes["a"] == nil)
    }

    @Test(.requiresMetal) func b5_openSceneResetsPerSceneState() throws {
        let (doc, p) = try twoSceneDoc()
        defer { p.remove() }
        doc.multiSelection = ["r"]
        doc.soloIds = ["r"]
        doc.workArea = 1...2
        doc.flashIds = ["r"]
        doc.open(scene: "b")
        #expect(doc.scene.id == "b")
        #expect(doc.multiSelection.isEmpty)
        #expect(doc.soloIds.isEmpty)
        #expect(doc.workArea == nil)
        #expect(doc.flashIds.isEmpty)
    }

    @Test(.requiresMetal) func b6_sideTablesGoWithTheirDocument() throws {
        var a = ArclightCore.Scene(id: "a", duration: 4)
        a.nodes = [shape("r", x: 400, y: 300)]
        let p = try TempProject("ki-b6", scenes: [a])
        defer { p.remove() }
        var firstId: ObjectIdentifier?
        do {
            let doc = try EditorDocument(url: p.url)
            firstId = ObjectIdentifier(doc)
            doc.libraryVersion = 7
            doc.setThemeToken("b6", .string("#ff0000"))
            #expect(doc.libraryVersion == 7)
            #expect(doc.canUndoTheme)
        }
        var inherited = false
        for _ in 0..<40 {
            let fresh = try EditorDocument(url: p.url)
            #expect(!fresh.canUndoTheme)
            if ObjectIdentifier(fresh) == firstId { inherited = fresh.libraryVersion != 0 || fresh.canUndoTheme }
        }
        #expect(!inherited)
    }

    @Test func b12_zoomInFromAFitAboveTheMaximumDoesNotShrink() {
        let vp = ViewportState()
        vp.viewSize = CGSize(width: 1000, height: 800); vp.canvas = CGSize(width: 50, height: 50); vp.pad = 24
        let fit = vp.fitScale
        #expect(fit > ViewZoom.maxScale)
        vp.zoom(by: 1.25, at: nil)
        #expect(vp.scale >= fit)
        vp.zoom(by: 0.8, at: nil)
        #expect(vp.scale < fit)
        #expect(ViewZoom.clamp(100) == ViewZoom.maxScale)
        #expect(ViewZoom.clamp(0.001, fit: 0.5) == ViewZoom.minScale)
    }

    @Test func b12_zoomOutFromAFitBelowTheMinimumDoesNotGrow() {
        let vp = ViewportState()
        vp.viewSize = CGSize(width: 1000, height: 800); vp.canvas = CGSize(width: 100_000, height: 100_000)
        vp.pad = 24
        let fit = vp.fitScale
        #expect(fit < ViewZoom.minScale)
        vp.zoom(by: 0.8, at: nil)
        #expect(vp.scale <= fit)
        vp.zoom(by: 2, at: nil)
        #expect(vp.scale > fit)
    }

    @Test func b15f_fmtTinyValuesHaveNoTrailingDot() {
        #expect(fmt(0.5) == "0.5")
        #expect(fmt(2) == "2")
        #expect(fmt(0.0004) == "0")
        #expect(fmt(-0.0004) == "0")
        #expect(fmt(2.0004) == "2")
        #expect(fmt(100.0002) == "100")
        #expect(fmt(1.05) == "1.05")
        #expect(fmt(-1.5) == "-1.5")
        #expect(fmt(10.25) == "10.25")
    }

    @Test(.requiresMetal) @MainActor func b15h_canvasSnapFollowsUiSnapping() throws {
        _ = NSApplication.shared
        let d = Pref.store
        let saved = d.object(forKey: Pref.snapping)
        defer { if let saved { d.set(saved, forKey: Pref.snapping) } else { d.removeObject(forKey: Pref.snapping) } }
        d.removeObject(forKey: Pref.snapping)

        var s = ArclightCore.Scene(id: "a", duration: 4)
        s.nodes = [shape("r", x: 900, y: 300)]

        func dragLines(snapping: Bool) throws -> [SnapLine] {
            let p = try TempProject("ki-b15h", scenes: [s])
            defer { p.remove() }
            d.set(snapping, forKey: Pref.snapping)
            let doc = try EditorDocument(url: p.url)
            doc.snapping = snapping
            doc.selection = "r"
            let vp = ViewportState()
            vp.viewSize = doc.canvasSize; vp.canvas = doc.canvasSize
            vp.setScale(1)
            let nodes = doc.evaluate()
            let layout = GizmoLayout.make(doc, nodes: nodes, scale: 1)
            let node = try #require(nodes.first { $0.node.id == "r" })
            let r = try #require(doc.canvasRect(node))
            let start = CGPoint(x: r.midX + 20, y: r.midY + 10)
            let session = GizmoSession()
            GizmoSession.heldKeys = []
            defer { GizmoSession.heldKeys = nil }
            session.begin(at: start, doc: doc, vp: vp, nodes: nodes, layout: layout)
            #expect(session.mode == .move)
            session.drag(
                to: CGPoint(x: start.x + 62, y: start.y), translation: CGSize(width: 62, height: 0), doc: doc, vp: vp)
            let lines = session.snapLines
            session.end(doc: doc)
            return lines
        }
        #expect(!(try dragLines(snapping: true)).isEmpty)
        let off = try dragLines(snapping: false)
        #expect(off.isEmpty)
    }
}
