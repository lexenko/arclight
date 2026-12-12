import AppKit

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
