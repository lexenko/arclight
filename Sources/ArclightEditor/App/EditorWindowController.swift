import AppKit
import ArclightCore
import SwiftUI

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    let doc: EditorDocument
    private let onClose: (EditorWindowController) -> Void
    private var cinemaMadeFullScreen = false

    static var frontmost: EditorWindowController? {
        (NSApp.keyWindow?.windowController ?? NSApp.mainWindow?.windowController) as? EditorWindowController
    }

    init(doc: EditorDocument, onClose: @escaping (EditorWindowController) -> Void) {
        self.doc = doc
        self.onClose = onClose
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1480, height: 920), styleMask: AppWindows.editorStyle,
            backing: .buffered, defer: false)
        w.minSize = NSSize(width: 1100, height: 680)
        w.title = doc.project.name
        w.representedURL = doc.url
        w.setFrameAutosaveName("arclight.editor")
        super.init(window: w)
        w.delegate = self
        w.collectionBehavior.insert(.fullScreenPrimary)
        AppWindows.configure(w, content: EditorView(doc: doc))
        (w.contentView as? AppHostingView<EditorView>)?.sizingOptions = []
        w.contentMinSize = NSSize(width: 1100, height: 640)
        AppWindows.addTitlebarToolbar(to: w, identifier: "arclight.editor")
        doc.onCinemaChange = { [weak self] on in self?.setCinema(on) }
        if !w.setFrameUsingName("arclight.editor") { w.center() }
        let f = w.frame, minF = w.frameRect(forContentRect: NSRect(origin: .zero, size: w.contentMinSize)).size
        if f.width < minF.width || f.height < minF.height {
            w.setFrame(
                NSRect(
                    origin: f.origin, size: NSSize(width: max(f.width, minF.width), height: max(f.height, minF.height))),
                display: false)
        }
        if let out = ProcessInfo.processInfo.environment["ARCLIGHT_SNAPSHOT"] { scheduleSnapshot(out) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { canLeaveProject() }

    func canLeaveProject() -> Bool {
        if doc.soundStudio.printing != nil {
            doc.flash("Finishing the sound edit. Use Undo to cancel it.")
            return false
        }
        guard doc.saveNow().succeeded else { return false }
        guard doc.existingChats?.persistence.retryAndFlush() == false else { return true }
        let alert = NSAlert()
        alert.messageText = "Chat changes haven’t been saved"
        alert.informativeText =
            "Check the project folder’s permissions and free space. Closing now will discard unsaved chat changes."
        alert.addButton(withTitle: "Keep Open")
        alert.addButton(withTitle: "Discard Chat Changes").hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        doc.resetMoment()
        doc.cancelAssetJob()
        doc.chatWindow?.close()
        doc.chatWindow = nil
        onClose(self)
    }

    @objc func undo(_ sender: Any?) { doc.undoLatest() }
    @objc func redo(_ sender: Any?) { doc.redoLatest() }
    @objc func copy(_ sender: Any?) { doc.copySelection() }
    @objc func cut(_ sender: Any?) { doc.cutSelection() }
    @objc func paste(_ sender: Any?) { doc.paste() }
    @objc func duplicateLayer(_ sender: Any?) { doc.duplicateSelection() }
    @objc func clearKeyframes(_ sender: Any?) { if let id = doc.selection { doc.clearAllAnimation(id) } }
    @objc func newScene(_ sender: Any?) { if doc.isThumbnail { doc.newThumbnail() } else { doc.newScene() } }
    @objc func saveDocument(_ sender: Any?) { if doc.saveNow().succeeded { doc.flash("Saved") } }
    @objc func toggleAIPanel(_ sender: Any?) { AIPanelState.toggle() }
    @objc func toggleLeftSidebar(_ sender: Any?) {
        let on = Pref.store.object(forKey: Pref.leftVisible) as? Bool ?? true
        Pref.store.set(!on, forKey: Pref.leftVisible)
    }
    @objc func toggleTimeline(_ sender: Any?) {
        let on = Pref.store.object(forKey: Pref.timelineVisible) as? Bool ?? true
        Pref.store.set(!on, forKey: Pref.timelineVisible)
    }
    @objc func toggleInspector(_ sender: Any?) { doc.toggleInspectorDock() }
    @objc func openChatWindow(_ sender: Any?) { doc.openChatWindow() }
    @objc func toggleViewerOnly(_ sender: Any?) { doc.viewerOnly.toggle() }
    @objc func toggleCinema(_ sender: Any?) { setCinema(!doc.cinema) }
    @objc func zoomIn(_ sender: Any?) { doc.zoomTimeline(by: 1.5) }
    @objc func zoomOut(_ sender: Any?) { doc.zoomTimeline(by: 1 / 1.5) }
    @objc func zoomFit(_ sender: Any?) { doc.zoomToFit() }
    @objc func toggleSnapping(_ sender: Any?) { doc.snapping.toggle() }
    @objc func showShortcuts(_ sender: Any?) { NotificationCenter.default.post(name: .showShortcuts, object: doc) }
    @objc func renameProject(_ sender: Any?) { NotificationCenter.default.post(name: .renameProject, object: doc) }
    @objc func revealProject(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([doc.url]) }
    @objc func exportDocument(_ sender: Any?) { NotificationCenter.default.post(name: .showExport, object: doc) }
    @objc func goHome(_ sender: Any?) { (NSApp.delegate as? AppDelegate)?.goHome(from: self) }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): return doc.canUndo || doc.canUndoTheme
        case #selector(redo(_:)): return doc.canRedo || doc.canRedoTheme
        case #selector(copy(_:)), #selector(cut(_:)), #selector(duplicateLayer(_:)), #selector(clearKeyframes(_:)):
            return doc.selection != nil
        case #selector(openChatWindow(_:)): return Pref.chatEnabled
        case #selector(toggleAIPanel(_:)):
            guard Pref.panelEnabled else { item.state = .off; return false }
            item.state = !doc.moment.isPresented && Pref.store.bool(forKey: Pref.aiPanel) ? .on : .off; return true
        case #selector(toggleLeftSidebar(_:)):
            item.state = (Pref.store.object(forKey: Pref.leftVisible) as? Bool ?? true) ? .on : .off; return true
        case #selector(toggleTimeline(_:)):
            item.state = (Pref.store.object(forKey: Pref.timelineVisible) as? Bool ?? true) ? .on : .off
            return !doc.isThumbnail
        case #selector(toggleInspector(_:)):
            let docked = doc.moment.isPresented || (AIPanelState.isOpen && !Pref.store.bool(forKey: Pref.aiFloating))
            item.state = (!docked && (Pref.store.object(forKey: Pref.rightVisible) as? Bool ?? true)) ? .on : .off
            return true
        case #selector(toggleViewerOnly(_:)): item.state = doc.viewerOnly ? .on : .off; return true
        case #selector(toggleCinema(_:)): item.state = doc.cinema ? .on : .off; return true
        case #selector(toggleSnapping(_:)): item.state = doc.snapping ? .on : .off; return true
        default: return true
        }
    }

    func setCinema(_ on: Bool) {
        guard let w = window, doc.cinema != on else { return }
        doc.cinema = on
        let isFull = w.styleMask.contains(.fullScreen)
        if on && !isFull { cinemaMadeFullScreen = true; w.toggleFullScreen(nil) }
        if !on && isFull && cinemaMadeFullScreen { cinemaMadeFullScreen = false; w.toggleFullScreen(nil) }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        if doc.cinema { cinemaMadeFullScreen = false; doc.cinema = false }
    }

    private func scheduleSnapshot(_ out: String) {
        let env = ProcessInfo.processInfo.environment
        let url = URL(fileURLWithPath: out)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            if let t = env["ARCLIGHT_SNAPSHOT_TIME"].flatMap(Double.init) { doc.time = t }
            if let s = env["ARCLIGHT_SNAPSHOT_SELECT"] { doc.selection = s }
            if let z = env["ARCLIGHT_SNAPSHOT_ZOOM"].flatMap(Double.init) { doc.zoomTimeline(by: z) }
            if let panel = env["ARCLIGHT_SNAPSHOT_PANEL"] {
                if panel == "settings" {
                    (NSApp.delegate as? AppDelegate)?.showSettings(nil)
                } else {
                    NotificationCenter.default.post(name: .showShortcuts, object: doc)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    let win =
                        panel == "settings"
                        ? NSApp.windows.first { $0.contentView is AppHostingView<SettingsView> }
                        : self.window?.attachedSheet
                    if let v = win?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: url)
                    }
                    if env["ARCLIGHT_SNAPSHOT_QUIT"] == "1" { NSApp.terminate(nil) }
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [self] in
                guard let w = window, let view = w.contentView,
                    let image = Offscreen.capture(view, in: w, size: view.bounds.size, doc: doc, time: doc.time)
                else { return }
                try? Offscreen.png(image)?.write(to: url)
                if env["ARCLIGHT_SNAPSHOT_QUIT"] == "1" { NSApp.terminate(nil) }
            }
        }
    }
}
