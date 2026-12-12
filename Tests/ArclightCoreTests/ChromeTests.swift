import AppKit
import Foundation
import SwiftUI
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct ChromeTests {

    @Test func titlebarDoubleClickFollowsSystemSetting() {
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: nil, miniaturizeOnDoubleClick: nil) == .zoom)
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: "Maximize", miniaturizeOnDoubleClick: nil) == .zoom)
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: "Fill", miniaturizeOnDoubleClick: nil) == .zoom)
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: "Minimize", miniaturizeOnDoubleClick: nil) == .minimize)
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: "None", miniaturizeOnDoubleClick: true) == .none)
        #expect(TitlebarDoubleClick.action(actionOnDoubleClick: nil, miniaturizeOnDoubleClick: true) == .minimize)
    }

    @Test @MainActor func appWindowsNeverMoveFromTheirContent() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .fullSizeContentView],
            backing: .buffered, defer: true)
        w.isMovableByWindowBackground = true
        AppWindows.configure(w, background: .panel, content: Text("x"))
        #expect(!w.isMovableByWindowBackground)
        #expect(w.titlebarAppearsTransparent)
        #expect(w.contentView?.mouseDownCanMoveWindow == false)
        #expect((w.contentView as? ThemedWindowContent)?.windowBackground == .panel)
        #expect(WindowDragArea.DragView().mouseDownCanMoveWindow == false)
    }

    @Test @MainActor func applyThemeUpdatesEverything() {
        let d = Pref.store
        let saved = d.string(forKey: Pref.theme)
        defer {
            if let saved { d.set(saved, forKey: Pref.theme) } else { d.removeObject(forKey: Pref.theme) }
            AppTheme.resetForTesting()
        }
        AppTheme.resetForTesting()
        AppTheme.apply(.dark)
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered,
            defer: true)
        AppWindows.configure(w, content: Text("x"))
        #expect(w.appearance?.name == .darkAqua)

        var posted = 0
        let token = NotificationCenter.default.addObserver(forName: .appThemeChanged, object: nil, queue: nil) { _ in
            posted += 1
        }
        defer { NotificationCenter.default.removeObserver(token) }
        AppTheme.apply(.gruvboxLight)
        #expect(d.string(forKey: Pref.theme) == AppTheme.gruvboxLight.rawValue)
        #expect(AppTheme.current == .gruvboxLight && !UI.isDark)
        #expect(posted == 1)
        AppTheme.apply(.gruvboxLight)
        #expect(posted == 1)

        d.set(AppTheme.nord.rawValue, forKey: Pref.theme)
        AppTheme.syncFromDefaults()
        #expect(AppTheme.current == .nord && UI.isDark && posted == 2)
    }

    @Test func windowBackgroundRoles() {
        let p = AppTheme.light.palette
        #expect(WindowBackground.bg.color(p) == p.bg && WindowBackground.panel.color(p) == p.panel)
    }

    @Test func draftFollowsModelUntilTyped() {
        var f = FieldDraft("5")
        f.sync("5.1", focused: false)
        #expect(f.text == "5.1")
        f.sync("5.2", focused: true)
        #expect(f.text == "5.2" && !f.isDirty)
        #expect(f.finish("5.2") == nil)
        f.edit("7")
        f.sync("5.3", focused: true)
        #expect(f.text == "7")
        #expect(f.finish("5.3") == "7")
        #expect(f.text == "5.3")
        f.edit("9")
        f.sync("6", focused: false)
        #expect(f.text == "6" && !f.isDirty)
        f.edit("6")
        #expect(f.finish("6") == nil)
    }

    func makeScrubDoc() throws -> (EditorDocument, TempProject) {
        var s = ArclightCore.Scene(id: "s", duration: 4)
        s.nodes = [
            Node(
                id: "a", type: "shape",
                props: [
                    "x": .keys([Keyframe(t: 0, v: 0), Keyframe(t: 3, v: 100)]),
                    "anchor": .value([0, 0]),
                ])
        ]
        return try makeDoc(scene: s)
    }

    @Test(.requiresMetal) func durationScrubMovesEndLiveAsOneUndo() throws {
        let (doc, project) = try makeScrubDoc()
        defer { project.remove() }
        let f = Schema.sceneFields.first { $0.name == "duration" }!
        let slot = doc.slot(.scene, "duration", field: f)
        doc.scrub(slot, 4, .began)
        for v in stride(from: 4.0, through: 2.0, by: -0.1) {
            doc.scrub(doc.slot(.scene, "duration", field: f), v, .changed)
            #expect(abs(doc.scene.duration - (v * doc.fps).rounded() / doc.fps) < 1e-9)
        }
        doc.scrub(slot, 2, .ended)
        #expect(abs(doc.scene.duration - 2) < 1e-9)
        #expect(doc.slot(.scene, "duration", field: f).shown == .number(doc.scene.duration))
        doc.undo()
        #expect(doc.scene.duration == 4)
    }

    @Test(.requiresMetal) func vectorComponentScrub() throws {
        let (doc, project) = try makeScrubDoc()
        defer { project.remove() }
        let f = Field("anchor", .vector(labels: ["x", "y"], unit: "px"), "")
        let s = doc.slot(.node("a"), "anchor", field: f)
        #expect(vectorScrubStep(s, [0, 0]) == 1)
        #expect(
            vectorScrubStep(
                doc.slot(.node("a"), "anchor", field: Field("trim", .vector(labels: ["s", "e"]), "")), [0, 1]) == 0.01)
        let scrub = try #require(
            vectorScrub(doc, s) { i, v in
                var a = doc.slot(.node("a"), "anchor", field: f).shown?.doubles ?? [0, 0]
                a[i] = v
                doc.write(s, .array(a.map { .number($0) }))
            })
        scrub(1, 0, .began)
        scrub(1, 10, .changed)
        scrub(1, 25, .changed)
        scrub(1, 25, .ended)
        #expect(doc.scene.node("a")?.props["anchor"] == .value([0, 25]))
        doc.undo()
        #expect(doc.scene.node("a")?.props["anchor"] == .value([0, 0]))
    }
}
