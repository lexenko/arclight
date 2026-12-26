import AppKit
import ArclightCore
import MetalKit
import SwiftUI

enum Offscreen {
    private static let origin = NSPoint(x: -40000, y: -40000)

    private(set) static var isActive = false
    private static var usesThrowawayStore = false
    static let throwawayFolder = FileManager.default.temporaryDirectory.appendingPathComponent(
        "arclight-offscreen-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)")

    @discardableResult
    static func startApp() -> NSApplication {
        isActive = true
        KeychainStore.backend = NoKeychain()
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) {
            ($0.object as? NSMenu)?.cancelTrackingWithoutAnimation()
        }
        if let m = class_getInstanceMethod(
            NSPopUpButtonCell.self, #selector(NSPopUpButtonCell.trackMouse(with:in:of:untilMouseUp:)))
        {
            let ignore: @convention(block) (NSPopUpButtonCell, NSEvent, NSRect, NSView, Bool) -> Bool = {
                _, _, _, _, _ in
                false
            }
            method_setImplementation(m, imp_implementationWithBlock(ignore))
        }
        if !usesThrowawayStore {
            usesThrowawayStore = true
            if let d = Pref.throwawayStore(in: throwawayFolder) { Pref.store = d }
            atexit { try? FileManager.default.removeItem(at: Offscreen.throwawayFolder) }
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        return app
    }

    static func openDocument(_ path: String) throws -> EditorDocument {
        EditorDocument.recordRecents = false
        return try EditorDocument(url: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
    }

    static func window(_ size: NSSize, style: NSWindow.StyleMask = [.borderless]) -> NSWindow {
        let w = NSWindow(
            contentRect: NSRect(origin: origin, size: size), styleMask: style, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        return w
    }

    @discardableResult
    static func host<V: View>(_ root: V, in w: NSWindow) -> NSView {
        let host = AppHostingView(rootView: root.themedRoot())
        host.frame = NSRect(origin: .zero, size: w.contentRect(forFrameRect: w.frame).size)
        w.contentView = host
        return host
    }

    static func titledWindow<V: View>(_ size: NSSize, fillsTitlebar: Bool = false, content: V) -> NSWindow {
        let w = NSWindow(
            contentRect: NSRect(origin: origin, size: size), styleMask: AppWindows.editorStyle, backing: .buffered,
            defer: false)
        AppWindows.configure(w, fillsTitlebar: fillsTitlebar, content: content)
        AppWindows.addTitlebarToolbar(to: w, identifier: "probe")
        return w
    }

    static func pump(_ seconds: Double, step: Double = 0.005, each: () -> Void = {}) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(step)); each() }
    }

    static func settledDrawing(_ host: NSView, interval: Double = 0.25, limit: Double = 10) -> NSBitmapImageRep? {
        func draw() -> NSBitmapImageRep? {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: rep)
            return rep
        }
        func same(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Bool {
            guard let pa = a.bitmapData, let pb = b.bitmapData, a.bytesPerRow == b.bytesPerRow,
                a.pixelsHigh == b.pixelsHigh
            else { return false }
            return memcmp(pa, pb, a.bytesPerRow * a.pixelsHigh) == 0
        }
        let end = Date().addingTimeInterval(limit)
        var last = draw(), unchanged = 0
        while unchanged < 2 && Date() < end {
            pump(interval, step: 0.05) { host.layoutSubtreeIfNeeded() }
            let next = draw()
            if let a = last, let b = next, same(a, b) { unchanged += 1 } else { unchanged = 0 }
            last = next
        }
        if unchanged < 2 {
            FileHandle.standardError.write("snapshot: the view didn't settle in \(limit) s\n".data(using: .utf8)!)
        }
        return last
    }

    static func capture(
        _ host: NSView, in w: NSWindow, size: NSSize, doc: EditorDocument, time: Double,
        drawing: NSBitmapImageRep? = nil
    ) -> NSImage? {
        guard let rep = drawing ?? host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        if drawing == nil { host.cacheDisplay(in: host.bounds, to: rep) }
        let image = NSImage(size: size)
        image.lockFocus()
        rep.draw(in: NSRect(origin: .zero, size: size))
        if let mtk = find(MTKView.self, in: host), mtk.bounds.width > 4,
            let frame = try? doc.renderer.image(
                scene: doc.overview?.active ?? doc.momentPicture, project: doc.project, assets: doc.assets,
                time: doc.overview.map { Double($0.shot.local) / $0.timeline.fps } ?? time,
                scale: Double(mtk.bounds.width) * 2 / Double(doc.canvasSize.width))
        {
            var r = mtk.convert(mtk.bounds, to: host)
            if host.isFlipped { r.origin.y = host.bounds.height - r.maxY }
            NSGraphicsContext.current?.cgContext.draw(frame, in: r)
            if let p = FloatingRegions.rect(for: w) {
                let pr = NSRect(x: p.minX, y: size.height - p.maxY, width: p.width, height: p.height)
                    .intersection(NSRect(origin: .zero, size: size))
                rep.draw(in: pr, from: pr, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            }
        }
        image.unlockFocus()
        return image
    }

    static func png(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff) else { return nil }
        return bmp.representation(using: .png, properties: [:])
    }

    static func find<T: NSView>(_ type: T.Type, in v: NSView) -> T? {
        if let t = v as? T { return t }
        for s in v.subviews { if let f = find(type, in: s) { return f } }
        return nil
    }
}

final class SyntheticMouse {
    private let window: NSWindow
    private var time = ProcessInfo.processInfo.systemUptime

    init(_ window: NSWindow) { self.window = window }

    @discardableResult
    func send(_ type: NSEvent.EventType, _ p: NSPoint, after dt: Double, clickCount: Int, pressure: Float = 1) -> Bool {
        time += dt
        guard
            let e = NSEvent.mouseEvent(
                with: type, location: p, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: clickCount, pressure: pressure)
        else { return false }
        window.sendEvent(e)
        return true
    }
}

func debugTypeName(_ o: Any?) -> String {
    guard let o else { return "nil" }
    return String(describing: type(of: o)).replacingOccurrences(of: "<.*", with: "", options: .regularExpression)
}

private struct NoKeychain: KeychainStore.Backend {
    func contains(_ account: String) -> Bool { false }
    func read(_ account: String) -> String? { nil }
    func write(_ account: String, _ value: String?) throws {}
}
