import AppKit
import SwiftUI

enum FloatingRegions {
    private static var rects: [ObjectIdentifier: CGRect] = [:]
    private static var focused: Set<ObjectIdentifier> = []
    private static let focusMonitor = LocalEventMonitor([.leftMouseDown, .rightMouseDown]) { e in
        if let w = e.window {
            if contains(e) { focused.insert(ObjectIdentifier(w)) } else { focused.remove(ObjectIdentifier(w)) }
        }
        return e
    }

    static func set(_ r: CGRect?, for w: NSWindow) {
        let k = ObjectIdentifier(w)
        if let r { rects[k] = r } else { rects[k] = nil; focused.remove(k) }
    }

    static func rect(for w: NSWindow) -> CGRect? { rects[ObjectIdentifier(w)] }

    static func contains(windowPoint p: NSPoint, in w: NSWindow) -> Bool {
        guard let r = rects[ObjectIdentifier(w)], let v = w.contentView else { return false }
        let q = v.convert(p, from: nil)
        return r.contains(CGPoint(x: q.x, y: v.isFlipped ? q.y : v.bounds.height - q.y))
    }

    static func contains(_ e: NSEvent) -> Bool {
        guard let w = e.window else { return false }
        return contains(windowPoint: e.locationInWindow, in: w)
    }

    static func isFocused(_ w: NSWindow?) -> Bool { w.map { focused.contains(ObjectIdentifier($0)) } ?? false }

    static func installFocusTracking() { focusMonitor.install() }
}

private struct FloatingRegionModifier: ViewModifier {
    let rect: CGRect?
    @State private var window: NSWindow?

    func body(content: Content) -> some View {
        content
            .onChange(of: rect, initial: true) { _, next in
                if let window { FloatingRegions.set(next, for: window) }
            }
            .background(
                WindowObserver { w in
                    if let old = window, old !== w { FloatingRegions.set(nil, for: old) }
                    window = w
                    if let w { FloatingRegions.set(rect, for: w) }
                }
            )
            .onAppear { FloatingRegions.installFocusTracking() }
            .onDisappear { if let window { FloatingRegions.set(nil, for: window) } }
    }
}

private struct SelfFloatingRegionModifier: ViewModifier {
    @State private var rect: CGRect?

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { g in
                    let r = g.frame(in: .global)
                    Color.clear.onChange(of: r, initial: true) { _, next in
                        rect = next.isNull ? nil : next
                    }
                }
            )
            .floatingRegion(rect)
    }
}

extension View {
    func floatingRegion(_ rect: CGRect?) -> some View { modifier(FloatingRegionModifier(rect: rect)) }
    func floatingRegion() -> some View { modifier(SelfFloatingRegionModifier()) }
}
