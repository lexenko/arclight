import AppKit

enum MainMenu {
    private typealias W = EditorWindowController

    static func build() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let host = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            host.submenu = m
            main.addItem(host)
        }
        submenu("Arclight", appMenuItems())
        submenu("File", fileMenuItems())
        submenu("Edit", editMenuItems())
        submenu("Timeline", timelineMenuItems())
        submenu("View", viewMenuItems())
        submenu("Help", helpMenuItems())
        return main
    }

    private static func appMenuItems() -> [NSMenuItem] {
        [
            item("About Arclight", #selector(AppDelegate.showAbout(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
            .separator(),
            item("Hide Arclight", #selector(NSApplication.hide(_:)), "h"),
            item("Quit Arclight", #selector(NSApplication.terminate(_:)), "q"),
        ]
    }

    private static func fileMenuItems() -> [NSMenuItem] {
        [
            item("New Project…", #selector(AppDelegate.newDocument(_:)), "n"),
            item("Open Project…", #selector(AppDelegate.openDocument(_:)), "o"),
            item("Projects", #selector(W.goHome(_:)), "h", [.command, .shift]),
            .separator(),
            item("New Scene", #selector(W.newScene(_:)), "n", [.command, .shift]),
            item("New Scene from Template…", #selector(W.newSceneFromTemplate(_:)), "n", [.command, .option]),
            item("Save Scene as Template…", #selector(W.saveSceneAsTemplate(_:)), "s", [.command, .option, .shift]),
            item("Score a Video…", #selector(W.scoreVideo(_:)), ""),
            item("Import Assets…", #selector(W.importAssets(_:)), "i", [.command, .shift]),
            item("Rename Project…", #selector(W.renameProject(_:)), ""),
            item("Save", #selector(W.saveDocument(_:)), "s"),
            item("Export…", #selector(W.exportDocument(_:)), "e"),
            item("Export Clean Project…", #selector(W.exportCleanProject(_:))),
            item("Show in Finder", #selector(W.revealProject(_:)), "r", [.command, .shift]),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ]
    }

    private static func editMenuItems() -> [NSMenuItem] {
        [
            item("Undo", #selector(W.undo(_:)), "z"),
            item("Redo", #selector(W.redo(_:)), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Duplicate", #selector(W.duplicateLayer(_:)), "d"),
            item("Group", #selector(W.groupLayers(_:)), "g"),
            item("Ungroup", #selector(W.ungroupLayers(_:)), "g", [.command, .shift]),
            item("Clear Keyframes on Layer", #selector(W.clearKeyframes(_:)), ""),
        ]
    }

    private static func timelineMenuItems() -> [NSMenuItem] {
        [
            item("Zoom In", #selector(W.zoomIn(_:)), "="),
            item("Zoom Out", #selector(W.zoomOut(_:)), "-"),
            item("Zoom to Fit                ⇧Z", #selector(W.zoomFit(_:)), ""),
            .separator(),
            item("Snapping                    N", #selector(W.toggleSnapping(_:)), ""),
        ]
    }

    private static func viewMenuItems() -> [NSMenuItem] {
        [
            item("Viewer Only", #selector(W.toggleViewerOnly(_:)), "f"),
            item("Cinema Viewer             P", #selector(W.toggleCinema(_:)), "f", [.command, .shift]),
            .separator(),
            item("Left Sidebar", #selector(W.toggleLeftSidebar(_:)), "l", [.command, .option]),
            item("Timeline", #selector(W.toggleTimeline(_:)), "t", [.command, .option]),
            item("Properties Inspector", #selector(W.toggleInspector(_:)), "i", [.command, .option]),
            item("AI Panel", #selector(W.toggleAIPanel(_:)), "a", [.command, .option]),
            item("Chats Window", #selector(W.openChatWindow(_:)), "a", [.command, .shift]),
            appThemeMenu(),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ]
    }

    private static func helpMenuItems() -> [NSMenuItem] {
        [
            item("Keyboard Shortcuts", #selector(W.showShortcuts(_:)), "?"),
            .separator(),
            item("Quick Start Tutorial…", #selector(AppDelegate.showTutorial(_:))),
            item("What’s New…", #selector(AppDelegate.showNews(_:))),
            item("Documentation", #selector(AppDelegate.showDocs(_:))),
            item("Arclight on GitHub", #selector(AppDelegate.showRepo(_:))),
            item("Support Arclight on Ko-fi…", #selector(AppDelegate.showSupport(_:))),
            .separator(),
            item("Report a Bug on GitHub…", #selector(AppDelegate.reportBug(_:))),
            item("Request a Feature on GitHub…", #selector(AppDelegate.requestFeature(_:))),
            item("Email Feedback…", #selector(AppDelegate.emailFeedback(_:))),
            .separator(),
            item("Install & Security Guide…", #selector(AppDelegate.showInstallHelp(_:)), ""),
            .separator(),
            item("Record Click Diagnostics", #selector(AppDelegate.toggleClickTrace(_:)), ""),
            item("Show Click Log", #selector(AppDelegate.showClickLog(_:)), ""),
        ]
    }

    private static func item(
        _ title: String, _ action: Selector?, _ key: String = "",
        _ mods: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        return i
    }

    private static func appThemeMenu() -> NSMenuItem {
        let m = NSMenuItem(title: "App Theme", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: "App Theme")
        for t in AppTheme.allCases {
            let i = NSMenuItem(title: t.title, action: #selector(AppDelegate.setAppTheme(_:)), keyEquivalent: "")
            i.representedObject = t.rawValue
            i.state = t == AppTheme.current ? .on : .off
            sub.addItem(i)
        }
        m.submenu = sub
        return m
    }
}
