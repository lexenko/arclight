import AppKit
import ArclightCore

public enum EditorApp {
    public static func run(open path: String?, sound: Bool = false) {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        delegate.initialPath = path
        delegate.initialSound = sound
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
