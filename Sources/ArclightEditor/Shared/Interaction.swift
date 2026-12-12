import AppKit
import SwiftUI

enum ClickSlop {
    static let slop: CGFloat = 4
    static let fastSlop: CGFloat = 12
    static let settle: TimeInterval = 0.12

    static func isDrag(distance: CGFloat, elapsed: TimeInterval) -> Bool {
        distance >= fastSlop || (distance >= slop && elapsed >= settle)
    }

    static func distance(_ t: CGSize) -> CGFloat { hypot(t.width, t.height) }
}

struct PressTracker {
    private(set) var start: Date?
    private(set) var dragging = false

    var isPressed: Bool { start != nil }

    mutating func begin(now: Date = Date()) { start = now; dragging = false }

    @discardableResult
    mutating func update(_ translation: CGSize, now: Date = Date()) -> Bool {
        guard let s = start else { return false }
        if !dragging, ClickSlop.isDrag(distance: ClickSlop.distance(translation), elapsed: now.timeIntervalSince(s)) {
            dragging = true
        }
        return dragging
    }

    mutating func end() -> Bool {
        defer { start = nil; dragging = false }
        return start != nil && !dragging
    }
}

extension View {
    func onClick(enabled: Bool = true, _ action: @escaping (Int) -> Void) -> some View {
        modifier(ClickModifier(enabled: enabled, action: action))
    }
}

private struct ClickModifier: ViewModifier {
    let enabled: Bool
    let action: (Int) -> Void
    @State private var press = PressTracker()

    func body(content: Content) -> some View {
        content.gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !press.isPressed { press.begin() }
                    press.update(g.translation)
                }
                .onEnded { g in
                    let click = press.isPressed ? press.end() : ClickSlop.distance(g.translation) < ClickSlop.fastSlop
                    if click {
                        ClickTrace.fired("row click"); action(max(1, NSApp.currentEvent?.clickCount ?? 1))
                    } else {
                        ClickTrace.fired(
                            "row press treated as drag (moved \(Int(ClickSlop.distance(g.translation)))pt)")
                    }
                }, including: enabled ? .all : .subviews)
    }
}

func withMotion(_ a: Animation, _ body: () -> Void) {
    if Motion.reduce { body() } else { withAnimation(a, body) }
}

enum OverlayInk {
    static var line: Color { UI.accent }
    static var halo: Color { UI.isDark ? Color.black.opacity(0.55) : Color.white.opacity(0.7) }
    static var chip: Color { UI.accent }
    static var chipText: Color { UI.onAccent }
}

extension Shape {
    func overlayStroke(_ width: CGFloat = 1, dash: [CGFloat] = [], opacity: Double = 1) -> some View {
        ZStack {
            stroke(OverlayInk.halo.opacity(opacity), style: StrokeStyle(lineWidth: width + 2, dash: dash))
            stroke(OverlayInk.line.opacity(opacity), style: StrokeStyle(lineWidth: width, dash: dash))
        }
    }
}

enum ScrollClickGuard {
    private static var pressed = false
    private static var held: NSEvent?
    private static var droppedTouch = false
    private static var lastMomentum: TimeInterval = 0
    static let hold: TimeInterval = 0.2

    private static let buttons = LocalEventMonitor([.leftMouseDown, .leftMouseUp]) { e in
        pressed = e.type == .leftMouseDown
        if pressed, held != nil {
            held = nil
            droppedTouch = true
            ClickTrace.note("dropped a trackpad touch just before the press (would have cancelled the click)")
        }
        return e
    }

    private static let scrolls = LocalEventMonitor(.scrollWheel) { e in
        if !e.momentumPhase.isEmpty { lastMomentum = e.timestamp }
        if shouldDrop(e) {
            ClickTrace.note("dropped a zero-movement trackpad scroll during the press (would have cancelled the click)")
            return nil
        }
        let still = e.scrollingDeltaX == 0 && e.scrollingDeltaY == 0 && e.momentumPhase.isEmpty
        if still, e.phase.contains(.cancelled), droppedTouch {
            droppedTouch = false
            return nil
        }
        if still, e.phase.contains(.mayBegin), e.timestamp - lastMomentum > 0.5 {
            deliverHeld()
            held = e
            DispatchQueue.main.asyncAfter(deadline: .now() + hold) { if held === e { deliverHeld() } }
            return nil
        }
        deliverHeld()
        return e
    }

    private static func deliverHeld() {
        guard let h = held else { return }
        held = nil
        NSApp.sendEvent(h)
    }

    static func install() {
        buttons.install()
        scrolls.install()
    }

    static func shouldDrop(_ e: NSEvent) -> Bool {
        shouldDrop(
            buttonDown: pressed, dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, phase: e.phase,
            momentum: e.momentumPhase)
    }

    static func shouldDrop(
        buttonDown: Bool, dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase
    ) -> Bool {
        guard buttonDown, momentum.isEmpty else { return false }
        if phase.contains(.mayBegin) || phase.contains(.cancelled) { return true }
        return dx == 0 && dy == 0
    }
}
