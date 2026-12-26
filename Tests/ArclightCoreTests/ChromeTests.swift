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
        #expect(w.contentView is AppHostingView<Text>)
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

extension ChromeTests {
    @MainActor @Test func tutorialFitsWindowAndKeepsProgressAcrossThemes() {
        let original = AppTheme.current
        let w = Offscreen.window(
            NSSize(width: ReleaseGuide.width, height: ReleaseGuide.height),
            style: [.titled, .closable, .fullSizeContentView])
        defer { w.orderOut(nil); AppTheme.apply(original) }
        var finished = false
        AppWindows.configure(
            w, background: .panel, fillsTitlebar: true,
            content: ReleaseGuide(news: false) { finished = true }.themedRoot())
        w.orderFrontRegardless()
        Offscreen.pump(0.25)
        let mouse = SyntheticMouse(w)
        for i in 0..<5 {
            #expect(abs(w.frame.height - ReleaseGuide.height) < 2)
            #expect(!finished)
            let next = NSPoint(x: ReleaseGuide.width - 48, y: 29)
            mouse.send(.mouseMoved, next, after: 0.02, clickCount: 0)
            mouse.send(.leftMouseDown, next, after: 0.02, clickCount: 1)
            mouse.send(.leftMouseUp, next, after: 0.05, clickCount: 1)
            Offscreen.pump(0.18)
            if i < 4 { AppTheme.apply(i.isMultiple(of: 2) ? .light : .vitesseDark) }
            Offscreen.pump(0.12)
        }
        #expect(finished)
    }
}

extension ChromeTests {
    @MainActor @Test func chatResizeTracksPointerFromFittedWidth() {
        let w = Offscreen.window(NSSize(width: 100, height: 100), style: [.borderless])
        defer { w.orderOut(nil) }
        var writes: [Double] = []
        let handle = SideResizeHandle(
            width: Binding(get: { 520 }, set: { writes.append($0) }), range: 320...720, growsRight: false,
            fittedWidth: 420)
        w.contentView = NSHostingView(rootView: handle.frame(width: 100, height: 100).themedRoot())
        w.orderFrontRegardless()
        Offscreen.pump(0.15)
        let mouse = SyntheticMouse(w)
        mouse.send(.leftMouseDown, NSPoint(x: 50, y: 50), after: 0.02, clickCount: 1)
        for x in [30, 15] {
            mouse.send(.leftMouseDragged, NSPoint(x: x, y: 50), after: 0.05, clickCount: 1)
            #expect(writes.last == Double(470 - x))
        }
        mouse.send(.leftMouseUp, NSPoint(x: 15, y: 50), after: 0.05, clickCount: 1)
        Offscreen.pump(0.1)
        #expect(writes.last == 455)
    }
}

extension ChromeTests {
    @MainActor @Test func splitterGuttersFollowThemeWithoutReopening() throws {
        let original = AppTheme.current
        let w = Offscreen.window(NSSize(width: 70, height: 70))
        defer { w.orderOut(nil); AppTheme.apply(original) }
        let host = Offscreen.host(
            ZStack {
                Color(nsColor: .magenta)
                SideResizeHandle(width: .constant(420), range: 320...720, growsRight: false)
                ResizeHandle(height: .constant(240))
            }.frame(width: 70, height: 70), in: w)
        w.orderFrontRegardless()
        for theme in [AppTheme.light, .vitesseDark, .light] {
            AppTheme.apply(theme)
            Offscreen.pump(0.1)
            let image = try #require(Offscreen.settledDrawing(host, interval: 0.05, limit: 1))
            // Sample two points away from the hairline, where the old transparent handles leaked the background.
            for (x, y) in [(33, 15), (15, 33)] {
                let pixel = try #require(
                    image.colorAt(x: image.pixelsWide * x / 70, y: image.pixelsHigh * y / 70)?.usingColorSpace(.sRGB))
                #expect(abs(pixel.redComponent - pixel.greenComponent) < 0.08)
                #expect(theme == .light ? pixel.greenComponent > 0.85 : pixel.greenComponent < 0.25)
            }
        }
    }
}

extension ChromeTests {
    @MainActor @Test(.requiresMetal) func externalActivityWorksWithoutCreatingChat() throws {
        let (doc, folder) = try makeScrubDoc()
        defer { folder.remove() }
        let keys = [Pref.chatFeature, Pref.agentsFeature, Pref.scriptFeature]
        let saved = keys.map { Pref.store.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { PrefChanges.shared.write(key, value) } }
        PrefChanges.shared.write(Pref.chatFeature, false)
        PrefChanges.shared.write(Pref.agentsFeature, true)
        PrefChanges.shared.write(Pref.scriptFeature, false)
        #expect(Pref.panelEnabled)
        doc.openChatWindow()
        #expect(doc.chatWindow == nil)
        let w = Offscreen.window(NSSize(width: 420, height: 680))
        defer { w.orderOut(nil) }
        let host = Offscreen.host(DockedAIPane(doc: doc), in: w)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        #expect(doc.existingChats == nil)
        PrefChanges.shared.write(Pref.agentsFeature, false)
        #expect(!Pref.panelEnabled)
        PrefChanges.shared.write(Pref.chatFeature, true)
        #expect(Pref.panelEnabled && !Pref.agentsEnabled)
    }
}

@Test func shortcutSearchMatchesLabelsAndModifierNames() {
    let groups = Shortcuts.left + Shortcuts.right
    #expect(Shortcuts.search("cmd + shift + n", in: groups).flatMap(\.items).map(\.action) == ["New scene"])
    #expect(Shortcuts.search("⌘0", in: groups).first?.items.first?.action == "Fit canvas in viewer")
    #expect(Shortcuts.search("playback", in: groups).first?.items.count == Shortcuts.left[0].items.count)
    #expect(Shortcuts.search("zoom to fit", in: Shortcuts.thumbnailLeft).first?.items.first?.keys == ["⇧1"])
    #expect(Shortcuts.search("zoom artboard", in: Shortcuts.thumbnailLeft).first?.items.count == 2)
    #expect(Shortcuts.search("no match here", in: groups).isEmpty)
}

@Test func insertedHeadingsFindTheRightSceneInLongScripts() {
    var s = ArclightCore.Scene(id: "a")
    s.name = "Opening"
    let script =
        "A different intro\n## Other [aa]\n" + String(repeating: "b", count: 2000) + "\n" + ProjectScript.heading(s)
        + "\nTarget narration"
    #expect(ProjectScript.excerpt(script, scene: "a")?.contains("Target narration") == true)
}

extension ChromeTests {
    @MainActor @Test func animatedTabsSwitchOnClick() {
        let w = Offscreen.window(NSSize(width: 300, height: 40))
        defer { w.orderOut(nil) }
        var all = false
        let tabs = AnimatedTabs(
            options: [false, true], selection: Binding(get: { all }, set: { all = $0 }), fill: true
        ) { $0 ? "All properties" : "Essentials" }
        Offscreen.host(tabs.frame(width: 300, height: 40), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.1)
        let mouse = SyntheticMouse(w)
        mouse.send(.leftMouseDown, NSPoint(x: 220, y: 20), after: 0.02, clickCount: 1)
        mouse.send(.leftMouseUp, NSPoint(x: 220, y: 20), after: 0.05, clickCount: 1)
        Offscreen.pump(0.1)
        #expect(all)
    }
}

@MainActor @Test func localizedPreviewsHaveSeparateCacheKeys() {
    let url = URL(fileURLWithPath: "/tmp/preview-test.arclight")
    let scene = ArclightCore.Scene(id: "intro")
    var variant = LanguageVariant()
    variant.text["Hello"] = "Hola"
    let first = LibraryThumbs.sceneKey(scene, url, 192, variant)
    #expect(first != LibraryThumbs.sceneKey(scene, url, 192, nil))
    variant.text["Hello"] = "Hallo"
    #expect(first != LibraryThumbs.sceneKey(scene, url, 192, variant))
}

extension ChromeTests {
    private final class MenuState: ObservableObject {
        @Published var shown = false
        @Published var tall = false
    }

    private struct MenuFixture: View {
        @ObservedObject var menu: MenuState

        var body: some View {
            Text("Options").fastPopover(isPresented: $menu.shown) {
                Color(red: 0, green: 1, blue: 0).frame(width: 316, height: menu.tall ? 331 : 62)
            }
        }
    }

    @MainActor @Test func menuContentsFillTheirPanelOnOpenAndResize() async throws {
        _ = NSApplication.shared
        let menu = MenuState()
        let w = Offscreen.window(NSSize(width: 600, height: 650))
        defer {
            w.dismissFastPopovers()
            w.close()
        }
        let host = Offscreen.host(MenuFixture(menu: menu), in: w)
        w.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        menu.shown = true
        for tall in [false, true, false] {
            menu.tall = tall
            for _ in 0..<5 {
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.async { continuation.resume() }
                }
                host.layoutSubtreeIfNeeded()
            }
            let panel = try #require(w.childWindows?.first)
            let view = try #require(panel.contentView)
            #expect(panel.frame.maxX < 0)
            #expect(view.bounds.size == NSSize(width: 316, height: tall ? 331 : 62))
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            // A menu can respond to clicks even when its drawing is clipped.
            for x in [32, bitmap.pixelsWide - 32] {
                let sample = try #require(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
                #expect(sample.alphaComponent > 0.95)
                #expect(sample.greenComponent > sample.redComponent)
            }
        }
    }

    @MainActor @Test(.requiresMetal) func styleTabsKeepPopoverSize() throws {
        let (doc, project) = try makeScrubDoc()
        defer { project.remove() }
        let w = Offscreen.window(NSSize(width: 400, height: 340))
        defer { w.orderOut(nil) }
        let host = Offscreen.host(VisualStyleEditor(doc: doc, close: {}), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.15)
        let initial = host.fittingSize
        w.setContentSize(initial)
        Offscreen.pump(0.1)
        let mouse = SyntheticMouse(w)
        for x in [200, 320, 78, 200, 78] {
            let tab = NSPoint(x: CGFloat(x), y: initial.height - 29)
            mouse.send(.leftMouseDown, tab, after: 0.02, clickCount: 1)
            mouse.send(.leftMouseUp, tab, after: 0.03, clickCount: 1)
            Offscreen.pump(0.08)
            #expect(host.fittingSize == initial)
        }
    }
}

extension ChromeTests {
    @MainActor @Test(.requiresMetal) func quickNotesFocusAndCollectOneDraft() throws {
        let (doc, project) = try makeScrubDoc()
        let w = Offscreen.window(NSSize(width: 328, height: 220), style: [.titled])
        defer { w.orderOut(nil); project.remove() }
        let notes = NotePresenter()
        notes.begin(doc.chat, doc.layerNoteReferences(["title", "photo"]))
        let request = try #require(notes.request)
        Offscreen.host(QuickNoteEditor(request: request) { notes.dismiss(save: $0) }, in: w)
        w.makeKeyAndOrderFront(nil)
        Offscreen.pump(0.25)
        let editor = try #require(w.firstResponder as? NSTextView)
        editor.insertText("Bigger", replacementRange: editor.selectedRange())
        Offscreen.pump(0.06)
        #expect(request.entries.first?.note == "Bigger")
        notes.dismiss()
        notes.begin(doc.chat, ["“An AI reply”"])
        notes.request?.entries[0].note = "Explain this"
        notes.dismiss(save: true)
        notes.begin(doc.chat, ["Discard"])
        notes.request?.entries[0].note = "Cancel"
        notes.dismiss(save: false)
        #expect(doc.chat.annotations.count == 3)
        #expect(doc.chat.composedText.contains("@title] — Bigger"))
        #expect(doc.chat.composedText.contains("“An AI reply” — Explain this"))
    }

    @MainActor @Test(.requiresMetal) func sidebarLauncherTogglesPanel() throws {
        let (doc, project) = try makeScrubDoc()
        let w = Offscreen.window(NSSize(width: 1400, height: 900))
        let keys = [Pref.aiPanel, Pref.leftVisible, Pref.agentsFeature, Pref.chatFeature, Pref.aiFloating]
        let saved = keys.map { Pref.store.object(forKey: $0) }
        defer {
            w.orderOut(nil)
            for (key, value) in zip(keys, saved) { PrefChanges.shared.write(key, value) }
            project.remove()
        }
        PrefChanges.shared.write(Pref.aiPanel, false)
        PrefChanges.shared.write(Pref.leftVisible, true)
        PrefChanges.shared.write(Pref.agentsFeature, false)
        PrefChanges.shared.write(Pref.aiFloating, false)
        PrefChanges.shared.write(Pref.chatFeature, true)
        Offscreen.host(EditorView(doc: doc), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.25)
        let mouse = SyntheticMouse(w)
        let point = NSPoint(x: 80, y: 25)
        for expected in [true, false] {
            mouse.send(.leftMouseDown, point, after: 0.02, clickCount: 1)
            mouse.send(.leftMouseUp, point, after: 0.03, clickCount: 1)
            Offscreen.pump(0.32)
            #expect(AIPanelState.isOpen == expected)
        }
        #expect(doc.existingChats != nil)
    }
}

extension ChromeTests {
    @MainActor @Test func secondaryClickAddressesOnlyTheVisibleLane() throws {
        let w = Offscreen.window(NSSize(width: 300, height: 140))
        defer { w.orderOut(nil) }
        var hits = [Int]()
        let stack = VStack(spacing: 0) {
            ForEach(0..<2) { i in
                Color.clear.frame(height: 70)
                    .timelineContext(at: { _ in
                        hits.append(i); return i
                    }) { lane, _ in Text("Lane \(lane)") }
            }
        }
        Offscreen.host(ScrollView { stack }, in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.2)
        for (y, lane) in [(25, 1), (110, 0)] {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .rightMouseDown, location: NSPoint(x: 90, y: y),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.sendEvent(event)
            Offscreen.pump(0.25)
            #expect(hits == [lane])
            #expect(w.childWindows?.filter(\.isVisible).count == 1)
            hits.removeAll()
        }
    }
}
