import AppKit
import SwiftUI

final class AppHostingView<Content: View>: NSHostingView<ThemedRoot<Content>>, ThemedWindowContent {
    nonisolated(unsafe) var windowBackground: WindowBackground = .bg

    override var mouseDownCanMoveWindow: Bool { false }
}

enum WindowBackground {
    case bg, panel
    func color(_ p: Palette) -> Color { self == .panel ? p.panel : p.bg }
}

protocol ThemedWindowContent: AnyObject {
    var windowBackground: WindowBackground { get }
}

enum AppWindows {
    static let editorStyle: NSWindow.StyleMask = [
        .titled, .closable, .miniaturizable, .resizable, .fullSizeContentView,
    ]

    static func configure<V: View>(
        _ w: NSWindow, background: WindowBackground = .bg, fillsTitlebar: Bool = false, content: V
    ) {
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = false
        w.isReleasedWhenClosed = false
        let host = AppHostingView(rootView: content.themedRoot())
        host.windowBackground = background
        if fillsTitlebar { host.safeAreaRegions = [] }
        w.contentView = host
        AppTheme.style(w)
    }

    static func open<V: View>(
        width: CGFloat, height: CGFloat, resizable: Bool = false, title: String? = nil,
        background: WindowBackground = .bg, fillsTitlebar: Bool = false, content: V
    ) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if resizable { style.insert(.resizable) }
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: style, backing: .buffered,
            defer: false)
        if let title { w.title = title }
        configure(w, background: background, fillsTitlebar: fillsTitlebar, content: content)
        w.center()
        w.makeKeyAndOrderFront(nil)
        return w
    }

    static func addTitlebarToolbar(to w: NSWindow, identifier: String) {
        let toolbar = NSToolbar(identifier: identifier)
        toolbar.allowsUserCustomization = false
        w.toolbar = toolbar
        w.toolbarStyle = .unifiedCompact
        w.titlebarSeparatorStyle = .none
    }
}

enum TitlebarDoubleClick: Equatable {
    case zoom, minimize, none

    static func action(actionOnDoubleClick: String?, miniaturizeOnDoubleClick: Bool?) -> TitlebarDoubleClick {
        switch actionOnDoubleClick?.lowercased() {
        case "minimize": return .minimize
        case "none": return .none
        case "maximize", "fill", "zoom": return .zoom
        default: return miniaturizeOnDoubleClick == true ? .minimize : .zoom
        }
    }

    static var current: TitlebarDoubleClick {
        let d = Pref.store
        return action(
            actionOnDoubleClick: d.string(forKey: "AppleActionOnDoubleClick"),
            miniaturizeOnDoubleClick: d.object(forKey: "AppleMiniaturizeOnDoubleClick") as? Bool)
    }

    func perform(on w: NSWindow) {
        guard !w.styleMask.contains(.fullScreen) else { return }
        switch self {
        case .zoom: if w.styleMask.contains(.resizable) { w.zoom(nil) }
        case .minimize: if w.styleMask.contains(.miniaturizable) { w.miniaturize(nil) }
        case .none: break
        }
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ v: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with e: NSEvent) {
            guard let w = window else { return }
            endEditing()
            if e.clickCount == 2 { TitlebarDoubleClick.current.perform(on: w); return }
            w.performDrag(with: e)
        }
    }
}
