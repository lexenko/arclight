import AppKit
import SwiftUI

@Observable final class ViewportState {
    var zoom: CGFloat?
    var pan: CGSize = .zero

    @ObservationIgnored var viewSize: CGSize = .zero
    @ObservationIgnored var canvas: CGSize = CGSize(width: 1920, height: 1080)
    @ObservationIgnored var pad: CGFloat = 24
    @ObservationIgnored weak var anchorView: NSView?
    let events = CanvasEvents()
    @ObservationIgnored var board: CGRect?
    func setBoard(_ r: CGRect?) { board = r }

    var fitScale: CGFloat { ViewZoom.fit(canvas: canvas, view: viewSize, pad: pad) }
    var scale: CGFloat { zoom ?? fitScale }
    var isFit: Bool { zoom == nil }

    func fit() { zoom = nil; pan = .zero }

    func setScale(_ s: CGFloat, at pointer: CGPoint? = nil) {
        let s0 = scale, s1 = ViewZoom.clamp(s, fit: fitScale)
        let p = pointer.map { CGPoint(x: $0.x - viewSize.width / 2, y: $0.y - viewSize.height / 2) } ?? .zero
        let newPan =
            pointer == nil
            ? CGSize(width: pan.width * s1 / max(s0, 1e-6), height: pan.height * s1 / max(s0, 1e-6))
            : ViewZoom.pan(zoomingFrom: s0, to: s1, at: p, pan: pan)
        zoom = s1
        pan = clamped(newPan, scale: s1)
    }

    func zoom(by f: CGFloat, at pointer: CGPoint?) { setScale(scale * f, at: pointer) }

    fileprivate func panBy(_ d: CGSize) {
        if zoom == nil { zoom = fitScale }
        pan = clamped(CGSize(width: pan.width + d.width, height: pan.height + d.height), scale: scale)
    }

    func setPan(_ p: CGSize) {
        if zoom == nil { zoom = fitScale }
        pan = clamped(p, scale: scale)
    }

    private func clamped(_ p: CGSize, scale s: CGFloat) -> CGSize {
        guard let b = board, b.width > canvas.width || b.height > canvas.height || b.minX < 0 || b.minY < 0 else {
            return ViewZoom.clampPan(
                p, canvas: CGSize(width: canvas.width * s, height: canvas.height * s), view: viewSize)
        }
        return ViewZoom.clampPan(p, board: b, canvas: canvas, scale: s, view: viewSize)
    }

    func fitBoard() {
        guard let b = board else { fit(); return }
        let s = ViewZoom.fit(canvas: b.size, view: viewSize, pad: pad)
        zoom = ViewZoom.clamp(s, fit: s)
        pan = CGSize(width: (canvas.width / 2 - b.midX) * s, height: (canvas.height / 2 - b.midY) * s)
    }

    func show(_ r: CGRect, zoomIn: Bool = false) {
        let s = zoomIn ? ViewZoom.clamp(ViewZoom.fit(canvas: r.size, view: viewSize, pad: pad * 3)) : scale
        zoom = s
        pan = CGSize(width: (canvas.width / 2 - r.midX) * s, height: (canvas.height / 2 - r.midY) * s)
    }

    func canvasPoint(_ p: CGPoint) -> CGPoint {
        ViewZoom.canvasPoint(p, view: viewSize, canvas: canvas, scale: scale, pan: pan)
    }

    var canvasOrigin: CGPoint {
        ViewZoom.canvasOrigin(view: viewSize, canvas: canvas, scale: scale, pan: pan)
    }
}

enum CanvasFocus {
    static var doc: ObjectIdentifier?
}

final class CanvasEvents {
    private var monitor: LocalEventMonitor?
    private var dollyEnd: DispatchWorkItem?
    private var dollying = false

    func install(doc: EditorDocument, vp: ViewportState) {
        guard monitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.scrollWheel, .magnify, .leftMouseDown, .rightMouseDown, .otherMouseDragged]
        let m = LocalEventMonitor(mask) { [weak self, weak doc, weak vp] e in
            guard let self, let doc, let vp else { return e }
            return self.handle(e, doc: doc, vp: vp)
        }
        m.install()
        monitor = m
    }

    func remove() {
        monitor?.remove()
        monitor = nil
    }

    private func local(_ e: NSEvent, _ vp: ViewportState) -> CGPoint? {
        guard let v = vp.anchorView, let w = v.window, e.window === w else { return nil }
        let p = v.convert(e.locationInWindow, from: nil)
        guard v.bounds.contains(p) else { return nil }
        if FloatingRegions.contains(windowPoint: e.locationInWindow, in: w) { return nil }
        return CGPoint(x: p.x, y: v.isFlipped ? p.y : v.bounds.height - p.y)
    }

    private func handle(_ e: NSEvent, doc: EditorDocument, vp: ViewportState) -> NSEvent? {
        let p = local(e, vp)
        switch e.type {
        case .leftMouseDown, .rightMouseDown:
            if p != nil {
                CanvasFocus.doc = ObjectIdentifier(doc)
            } else if e.window === vp.anchorView?.window, CanvasFocus.doc == ObjectIdentifier(doc) {
                CanvasFocus.doc = nil
            }
            return e
        default: break
        }
        guard let p, !doc.cinema else { return e }
        switch e.type {
        case .magnify:
            vp.zoom(by: 1 + e.magnification, at: p)
            return nil
        case .otherMouseDragged:
            vp.panBy(CGSize(width: e.deltaX, height: e.deltaY))
            return nil
        case .scrollWheel:
            let mods = e.modifierFlags
            let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 10
            let dx = e.hasPreciseScrollingDeltas ? e.scrollingDeltaX : e.scrollingDeltaX * 10
            if mods.contains(.command) {
                vp.zoom(by: exp(dy * 0.01), at: p)
            } else if mods.contains(.option), doc.canOrbitCamera {
                dolly(doc, factor: Float(exp(-dy * 0.01)))
            } else {
                vp.panBy(CGSize(width: dx, height: dy))
            }
            return nil
        default:
            return e
        }
    }

    private func dolly(_ doc: EditorDocument, factor: Float) {
        if !dollying { doc.beginGesture(); dollying = true }
        doc.dollyCamera(factor: factor)
        dollyEnd?.cancel()
        let w = DispatchWorkItem { [weak self, weak doc] in
            self?.dollying = false; doc?.endGesture()
        }
        dollyEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
}

struct ViewportAnchor: NSViewRepresentable {
    let vp: ViewportState

    final class PassView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isFlipped: Bool { true }
    }

    func makeNSView(context: Context) -> NSView {
        let v = PassView()
        vp.anchorView = v
        return v
    }

    func updateNSView(_ v: NSView, context: Context) { vp.anchorView = v }
}
