import AppKit
import SwiftUI

public enum ClickProbe {
    final class Counter: ObservableObject {
        @Published var hits: [String: Int] = [:]
        func hit(_ k: String) { hits[k, default: 0] += 1 }
    }

    struct Probe: View {
        @ObservedObject var c: Counter
        @State private var hover = false
        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                Button("plain") { c.hit("plain") }.buttonStyle(.plain).frame(width: 120, height: 30).hitArea()
                IconButton(symbol: "gear", help: "icon") { c.hit("icon") }.frame(width: 120, height: 30)
                Button("pill") { c.hit("pill") }.buttonStyle(PillButtonStyle()).frame(width: 120, height: 30)
                Text("onClick").frame(width: 120, height: 30).hitArea().onClick { _ in c.hit("onClick") }
                Text("tap").frame(width: 120, height: 30).hitArea().onTapGesture { c.hit("tap") }
                Button("hoverPlain") { c.hit("hoverPlain") }.buttonStyle(.plain).frame(width: 120, height: 30)
                    .background(hover ? UI.hover : .clear).hitArea().onHover { hover = $0 }.cursor(.pointingHand).help(
                        "x")
                HStack {
                    IconButton(symbol: "gear", help: "x") { c.hit("inDouble") }; Spacer()
                }
                .frame(width: 120, height: 30).hitArea().onTapGesture(count: 2) { c.hit("double") }
                HStack {
                    IconButton(symbol: "gear", help: "x") { c.hit("inDrag") }; Spacer()
                }
                .frame(width: 120, height: 30).hitArea().gesture(DragGesture(minimumDistance: 3).onChanged { _ in })
                ScrollView { IconButton(symbol: "gear", help: "x") { c.hit("inScroll") }.frame(width: 120, height: 30) }
                    .frame(width: 120, height: 30)
            }
            .padding(20).frame(
                width: 300, height: 560, alignment: .topLeading)
        }
    }

    public static func run() -> Int32 {
        Offscreen.startApp()
        let c = Counter()
        let w = Offscreen.window(NSSize(width: 300, height: 560))
        let host = Offscreen.host(Probe(c: c), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.5)
        host.layoutSubtreeIfNeeded()

        let names = ["plain", "icon", "pill", "onClick", "tap", "hoverPlain"]
        func centre(_ i: Int) -> NSPoint {
            let yTop = 20 + 15 + CGFloat(i) * 50
            let local = NSPoint(x: 80, y: host.isFlipped ? yTop : host.bounds.height - yTop)
            return host.convert(local, to: nil)
        }
        print("window \(w.frame.size), content \(host.bounds.size), first row at \(centre(0))")

        let mouse = SyntheticMouse(w)
        var step = 0.008
        func send(_ type: NSEvent.EventType, _ p: NSPoint) {
            mouse.send(type, p, after: step, clickCount: type == .mouseMoved ? 0 : 1)
        }

        let scenarios: [(String, Bool, CGFloat, Double)] = [
            ("still", false, 0, 0.3), ("moving-in, no drag", true, 0, 0), ("moving, drag 2pt", true, 2, 0),
            ("moving, drag 5pt", true, 5, 0), ("moving, drag 10pt", true, 10, 0), ("still, drag 5pt", false, 5, 0.3),
            ("0ms tap", true, 0, -1),
        ]
        var failures = 0
        for (label, moving, drag, pause) in scenarios {
            var line = label.padding(toLength: 22, withPad: " ", startingAt: 0)
            for (i, n) in names.enumerated() {
                let before = c.hits[n, default: 0]
                let p = centre(i)
                for k in stride(from: 6, through: 0, by: -1) {
                    send(.mouseMoved, NSPoint(x: p.x - CGFloat(k) * 8, y: p.y)); if !moving { Offscreen.pump(0.01) }
                }
                if pause > 0 { Offscreen.pump(pause) }
                if pause < 0 { step = 0 }
                send(.leftMouseDown, p)
                if drag > 0 {
                    for k in 1...3 { send(.leftMouseDragged, NSPoint(x: p.x + drag * CGFloat(k) / 3, y: p.y)) }
                }
                send(.leftMouseUp, NSPoint(x: p.x + drag, y: p.y))
                step = 0.008
                for k in 1...4 { send(.mouseMoved, NSPoint(x: p.x + drag + CGFloat(k) * 8, y: p.y)) }
                Offscreen.pump(0.15)
                let ok = c.hits[n, default: 0] > before
                if !ok { failures += 1 }
                line += " \(n)=\(ok ? "✓" : "✗")"
                send(.mouseMoved, NSPoint(x: 280, y: 5)); Offscreen.pump(0.1)
            }
            print(line)
        }
        print(failures == 0 ? "all clicks registered" : "\(failures) click(s) lost")
        return failures == 0 ? 0 : 1
    }

    public static func scrollCancel() -> Int32 {
        Offscreen.startApp()
        let c = Counter()
        let size = NSSize(width: 300, height: 560)
        let w = Offscreen.window(size)
        Offscreen.host(Probe(c: c), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.5)
        let names = ["plain", "icon", "pill", "onClick"]
        let mouse = SyntheticMouse(w)
        func mayBeginScroll(_ p: NSPoint) -> NSEvent? {
            guard
                let cg = CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0)
            else { return nil }
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 128)
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            let screen = w.convertPoint(toScreen: p)
            cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
            return NSEvent(cgEvent: cg)
        }
        for guarded in [false, true] {
            var line = guarded ? "with guard:    " : "without guard: "
            for (i, n) in names.enumerated() {
                let p = NSPoint(x: 80, y: size.height - (20 + 15 + CGFloat(i) * 50))
                let before = c.hits[n, default: 0]
                mouse.send(.mouseMoved, p, after: 0.008, clickCount: 1); Offscreen.pump(0.05)
                mouse.send(.leftMouseDown, p, after: 0.008, clickCount: 1); Offscreen.pump(0.004)
                if let s = mayBeginScroll(p) {
                    let drop =
                        guarded
                        && ScrollClickGuard.shouldDrop(
                            buttonDown: true, dx: s.scrollingDeltaX, dy: s.scrollingDeltaY,
                            phase: s.phase, momentum: s.momentumPhase)
                    if !drop { w.sendEvent(s) }
                }
                Offscreen.pump(0.004)
                mouse.send(.leftMouseUp, p, after: 0.008, clickCount: 1); Offscreen.pump(0.1)
                line += " \(n)=\(c.hits[n, default: 0] > before ? "✓" : "✗")"
            }
            print(line)
        }
        return 0
    }

    public static func taps() -> Int32 {
        let app = Offscreen.startApp()
        guard !app.isRunning else { return replayTaps() }
        // A bundled app can dequeue mouse events before AppKit has finished
        // launching, but SwiftUI won't accept the clicks. Test the production event
        // path after launch so local monitors also see the trackpad touches.
        let runner = TapReplay()
        app.delegate = runner
        app.run()
        return runner.result
    }

    private final class TapReplay: NSObject, NSApplicationDelegate {
        var result: Int32 = 1

        func applicationDidFinishLaunching(_ notification: Notification) {
            DispatchQueue.main.async {
                self.result = replayTaps()
                NSApp.stop(nil)
                // stop() takes effect after the next event. The offscreen window
                // has no user input to wake the application loop.
                if let wake = NSEvent.otherEvent(
                    with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
                {
                    NSApp.postEvent(wake, atStart: true)
                }
            }
        }
    }

    private static func replayTaps() -> Int32 {
        let c = Counter()
        let size = NSSize(width: 300, height: 560)
        let w = Offscreen.window(size)
        Offscreen.host(Probe(c: c), in: w)
        w.orderFrontRegardless()
        Offscreen.pump(0.5)
        let names = ["plain", "icon", "onClick", "hoverPlain", "inDouble", "inDrag", "inScroll"]
        let rows = [
            "plain": 0, "icon": 1, "pill": 2, "onClick": 3, "hoverPlain": 5, "inDouble": 6, "inDrag": 7, "inScroll": 8,
        ]
        var time = ProcessInfo.processInfo.systemUptime
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint, _ dt: Double) -> NSEvent? {
            time += dt
            return NSEvent.mouseEvent(
                with: type, location: p, modifierFlags: [], timestamp: time, windowNumber: w.windowNumber,
                context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: 0)
        }
        func touch(_ p: NSPoint, phase: Int64) -> NSEvent? {
            guard
                let cg = CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0)
            else { return nil }
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            let screen = w.convertPoint(toScreen: p)
            cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
            return NSEvent(cgEvent: cg)
        }
        func run(_ events: [NSEvent?]) {
            for e in events.compactMap({ $0 }) { NSApp.postEvent(e, atStart: false) }
            let end = Date().addingTimeInterval(0.35)
            while Date() < end {
                if let e = NSApp.nextEvent(
                    matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true)
                {
                    NSApp.sendEvent(e)
                }
            }
        }
        let scenarios: [(String, (NSPoint) -> [NSEvent?])] = [
            ("tap", { p in [mouse(.leftMouseDown, p, 0.01), mouse(.leftMouseUp, p, 0)] }),
            ("touch, tap", { p in [touch(p, phase: 128), mouse(.leftMouseDown, p, 0.08), mouse(.leftMouseUp, p, 0)] }),
            (
                "tap with touch inside",
                { p in
                    [
                        mouse(.leftMouseDown, p, 0.01), touch(p, phase: 128), touch(p, phase: 8),
                        mouse(.leftMouseUp, p, 0.016),
                    ]
                }
            ),
            (
                "touch, tap, cancel inside",
                { p in
                    [
                        touch(p, phase: 128), mouse(.leftMouseDown, p, 0.08), touch(p, phase: 8),
                        mouse(.leftMouseUp, p, 0.016),
                    ]
                }
            ),
        ]
        var lost = 0
        for guarded in [false, true] {
            if guarded { ScrollClickGuard.install() }
            print(guarded ? "with guard" : "without guard")
            for (label, events) in scenarios {
                var line = "  " + label.padding(toLength: 26, withPad: " ", startingAt: 0)
                for n in names {
                    let p = NSPoint(
                        x: n == "inDouble" || n == "inDrag" ? 31 : 80,
                        y: size.height - (20 + 15 + CGFloat(rows[n]!) * 50))
                    let before = c.hits[n, default: 0]
                    run([mouse(.mouseMoved, p, 0.05)] + events(p))
                    let ok = c.hits[n, default: 0] > before
                    if guarded && !ok { lost += 1 }
                    line += " \(n)=\(ok ? "✓" : "✗")"
                }
                print(line)
            }
        }
        print(lost == 0 ? "with the guard every tap registered" : "with the guard \(lost) tap(s) lost")
        return lost == 0 ? 0 : 1
    }
}
