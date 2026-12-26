import AppKit
import ArclightCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var initialPath: String?
    var initialSound = false
    private var windows: [EditorWindowController] = [] { didSet { publishPresence() } }
    private var welcome: NSWindow?
    private var newProjectWindow: NSWindow?
    private var newProjectCloseObserver: NSObjectProtocol?
    private var settingsWindow: NSWindow?
    private var guideWindow: NSWindow?
    private var installHelpWindow: NSWindow?
    private var keyMonitor: LocalEventMonitor?
    private var defaultsObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(350, forKey: "NSInitialToolTipDelay")
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didChooseEditorFeaturesV2") && !defaults.bool(forKey: "didChooseEditorFeatures")
            && !defaults.bool(forKey: "didShowAlphaTutorial") && defaults.object(forKey: Pref.recentProjects) == nil
        {
            for key in [Pref.chatFeature, Pref.agentsFeature, Pref.scriptFeature]
            where defaults.object(forKey: key) == nil {
                defaults.set(false, forKey: key)
            }
        }
        AppTheme.apply(AppTheme.stored)
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            AppTheme.syncFromDefaults()
        }
        NSApp.mainMenu = MainMenu.build()
        ScrollClickGuard.install()
        ClickTrace.installIfEnabled()
        let monitor = LocalEventMonitor([.keyDown, .keyUp]) { e in
            e.type == .keyUp ? KeyCommands.handleUp(e) : KeyCommands.handle(e)
        }
        monitor.install()
        keyMonitor = monitor
        if let p = initialPath { open(URL(fileURLWithPath: (p as NSString).expandingTildeInPath), sound: initialSound) }
        if windows.isEmpty { showWelcome() }
        if !UserDefaults.standard.bool(forKey: "didChooseEditorFeaturesV2") {
            UserDefaults.standard.set(true, forKey: "didChooseEditorFeaturesV2")
            showTutorial(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { open(u) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcome() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for w in windows where !w.canLeaveProject() {
            w.showWindow(nil)
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.presenceQueue.sync { Presence.write(EditorPresence(pid: getpid(), projects: [])) }
    }

    private func publishPresence() {
        let paths = windows.map { Presence.key($0.doc.url) }
        Self.presenceQueue.async { Presence.write(EditorPresence(pid: getpid(), projects: paths)) }
    }

    private static let presenceQueue = DispatchQueue(label: "arclight.presence", qos: .utility)

    func open(_ url: URL, sound: Bool = false) {
        if let existing = windows.first(where: { $0.doc.url.standardizedFileURL == url.standardizedFileURL }) {
            existing.window?.makeKeyAndOrderFront(nil); return
        }
        do {
            let doc = try EditorDocument(url: url)
            if sound { doc.setSoundStudioActive(true) }
            let wc = EditorWindowController(doc: doc) { [weak self] wc in self?.windows.removeAll { $0 === wc } }
            windows.append(wc)
            wc.showWindow(nil)
            welcome?.close(); welcome = nil
        } catch {
            let a = NSAlert(); a.messageText = "Could not open project"; a.informativeText = "\(error)"; a.runModal()
        }
    }

    func showWelcome() {
        if let w = welcome { w.makeKeyAndOrderFront(nil); return }
        welcome = AppWindows.open(
            width: 620, height: 420,
            content: WelcomeView(
                open: { [weak self] in self?.openDocument(nil) },
                new: { [weak self] in self?.newDocument(nil) },
                openURL: { [weak self] u in self?.open(u) }
            ).themedRoot())
    }

    func goHome(from wc: EditorWindowController) {
        guard wc.canLeaveProject() else { return }
        wc.close()
        showWelcome()
    }

    @objc func openDocument(_ sender: Any?) {
        if let u = FilePicker.project(message: "Choose an .arclight project") { open(u) }
    }

    @objc func newDocument(_ sender: Any?) {
        if let w = newProjectWindow { w.makeKeyAndOrderFront(nil); return }
        let w = AppWindows.open(
            width: 940, height: 600, resizable: true, title: "New Project",
            content: NewProjectView(
                create: { [weak self] u in
                    self?.newProjectWindow?.close(); self?.newProjectWindow = nil; self?.open(u)
                },
                cancel: { [weak self] in
                    self?.newProjectWindow?.close(); self?.newProjectWindow = nil
                }
            )
            .themedRoot())
        newProjectWindow = w
        newProjectCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: w, queue: nil
        ) { [weak self, weak w] _ in
            guard let self else { return }
            if self.newProjectWindow === w { self.newProjectWindow = nil }
            if let o = self.newProjectCloseObserver { NotificationCenter.default.removeObserver(o) }
            self.newProjectCloseObserver = nil
        }
    }

    @objc func showSettings(_ sender: Any?) { showSettings(tab: nil) }

    func showSettings(tab: String?, detail: AISettingsDetail? = nil) {
        let doc =
            (NSApp.keyWindow?.windowController as? EditorWindowController)?.doc
            ?? (NSApp.mainWindow?.windowController as? EditorWindowController)?.doc
            ?? windows.first?.doc
        settingsWindow?.close()
        settingsWindow = AppWindows.open(
            width: 640, height: 560, title: doc.map { "Settings — \($0.project.name)" } ?? "Settings",
            background: .panel, content: SettingsView(doc: doc, initialTab: tab, detail: detail).themedRoot())
    }

    @objc func showInstallHelp(_ sender: Any?) {
        installHelpWindow?.close()
        installHelpWindow = AppWindows.open(
            width: 560, height: 560, title: "Install & Security", background: .panel,
            content: InstallHelpView(close: { [weak self] in self?.installHelpWindow?.close() }).themedRoot())
    }

    private func guide(news: Bool) {
        guideWindow?.close()
        guideWindow = AppWindows.open(
            width: ReleaseGuide.width, height: ReleaseGuide.height,
            title: news ? "What’s New" : "Quick Start", background: .panel, fillsTitlebar: true,
            content: ReleaseGuide(news: news, close: { [weak self] in self?.guideWindow?.close() }).themedRoot())
    }

    @objc func showTutorial(_ sender: Any?) { guide(news: false) }
    @objc func showNews(_ sender: Any?) { guide(news: true) }
    @objc func showSupport(_ sender: Any?) {
        NSWorkspace.shared.open(ReleaseLinks.support)
    }

    @objc func showRepo(_ sender: Any?) { NSWorkspace.shared.open(ReleaseLinks.github) }
    @objc func showDocs(_ sender: Any?) { NSWorkspace.shared.open(ReleaseLinks.docs) }
    @objc func reportBug(_ sender: Any?) { NSWorkspace.shared.open(ReleaseLinks.issue(bug: true)) }
    @objc func requestFeature(_ sender: Any?) { NSWorkspace.shared.open(ReleaseLinks.issue(bug: false)) }
    @objc func emailFeedback(_ sender: Any?) { NSWorkspace.shared.open(ReleaseLinks.email) }

    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Arclight", .applicationVersion: ArclightVersion.number,
            .version: ArclightVersion.stage,
            .credits: NSAttributedString(string: "Arclight on GitHub", attributes: [.link: ReleaseLinks.github]),
        ])
    }

    @objc func toggleAIPanel(_ sender: Any?) { AIPanelState.toggle() }

    @objc func setAppTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = AppTheme(rawValue: raw) else { return }
        AppTheme.apply(t)
        sender.menu?.items.forEach { $0.state = ($0.representedObject as? String) == raw ? .on : .off }
    }

    @objc func toggleClickTrace(_ sender: NSMenuItem) { ClickTrace.enabled.toggle() }

    @objc func showClickLog(_ sender: Any?) {
        if FileManager.default.fileExists(atPath: ClickTrace.logURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([ClickTrace.logURL])
        }
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleClickTrace(_:)) { item.state = ClickTrace.enabled ? .on : .off }
        if item.action == #selector(setAppTheme(_:)) {
            item.state = (item.representedObject as? String) == AppTheme.current.rawValue ? .on : .off
        }
        return true
    }
}
