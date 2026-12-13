import AppKit
import ArclightCore
import SwiftUI

struct FloatingAIPanel: View {
    let doc: EditorDocument
    var pill: CGRect = .zero
    @Preference(Pref.aiPanel) private var open = false
    @Preference(Pref.aiFloat) private var raw = ""
    @Preference(Pref.aiPanelExpanded) private var expanded = false
    @Preference(Pref.aiFloating) private var floating = true
    @State private var drag: CGSize?
    @State private var resizeStart: CGRect?
    @State private var live: AIPanelLayout?
    @State private var window: NSWindow?
    @State private var region: CGRect?

    private var saved: AIPanelLayout { raw.isEmpty ? AIPanelLayout() : AIPanelLayout.decode(raw) ?? AIPanelLayout() }

    var body: some View {
        GeometryReader { g in
            let c = g.size
            let layout = live ?? saved
            let sheet = layout.isSheet(in: c) || (expanded && !layout.collapsed)
            let f = frame(layout, in: c, sheet: sheet)
            let origin = g.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                if open {
                    card(layout, frame: f, container: c, sheet: sheet)
                        .frame(width: f.width, height: f.height)
                        .offset(x: f.minX, y: f.minY)
                        .transition(transition(f.offsetBy(dx: origin.x, dy: origin.y)))
                }
            }
            .frame(width: c.width, height: c.height, alignment: .topLeading)
            .coordinateSpace(name: "aiFloatContainer")
            .onChange(of: open ? f.offsetBy(dx: origin.x, dy: origin.y) : .null, initial: true) { _, r in
                region = r.isNull ? nil : r
                if let window { FloatingRegions.set(region, for: window) }
            }
        }
        .background(
            WindowObserver { w in
                if let old = window, old !== w { FloatingRegions.set(nil, for: old) }
                window = w
                if let w { FloatingRegions.set(region, for: w) }
            }
        )
        .animation(Motion.snappy, value: open)
        .onAppear {
            FloatingRegions.installFocusTracking(); _ = AIPanelLayout.load()
        }
        .onDisappear { if let window { FloatingRegions.set(nil, for: window) } }
    }

    private func frame(_ l: AIPanelLayout, in c: CGSize, sheet: Bool) -> CGRect {
        if expanded && !l.collapsed {
            let m = AIPanelLayout.margin
            return CGRect(
                x: m, y: AIPanelLayout.topMargin, width: c.width - 2 * m, height: c.height - m - AIPanelLayout.topMargin
            )
        }
        let f = l.frame(in: c)
        guard let d = drag, !sheet else { return f }
        return AIPanelLayout.clamped(f.offsetBy(dx: d.width, dy: d.height), in: c)
    }

    private func transition(_ global: CGRect) -> AnyTransition {
        guard !Motion.reduce else { return .opacity }
        var anchor = UnitPoint.topTrailing
        if pill.width > 0, global.width > 0, global.height > 0 {
            anchor = UnitPoint(
                x: min(1, max(0, (pill.midX - global.minX) / global.width)),
                y: min(1, max(0, (pill.midY - global.minY) / global.height)))
        }
        return .scale(scale: 0.9, anchor: anchor).combined(with: .opacity)
    }

    private func card(_ l: AIPanelLayout, frame f: CGRect, container c: CGSize, sheet: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return AIPanelContent(
            doc: doc,
            floating: true,
            draggable: !sheet,
            expanded: expanded && !l.collapsed,
            collapsed: l.collapsed,
            toggleFloating: { withMotion(Motion.snappy) { floating = false } },
            toggleExpanded: {
                if l.collapsed { var n = saved; n.collapsed = false; raw = n.encoded }
                withMotion(Motion.snappy) { expanded.toggle() }
            },
            toggleCollapsed: {
                var n = saved; n.collapsed.toggle(); withMotion(Motion.snappy) { raw = n.encoded }
            },
            close: { open = false },
            onDragChanged: { translation in drag = translation },
            onDragEnded: {
                guard drag != nil else { return }
                let settled = l.settled(f, in: c)
                withMotion(Motion.snappy) {
                    drag = nil; raw = settled.encoded
                }
            }
        )
        .frame(maxHeight: .infinity, alignment: .top)
        .clipShape(shape)
        .background(
            shape.fill(UI.panel)
                .shadow(color: Color.black.opacity(UI.isDark ? 0.5 : 0.14), radius: 16, y: 6)
                .shadow(color: Color.black.opacity(UI.isDark ? 0.28 : 0.06), radius: 2, y: 1)
        )
        .overlay(shape.strokeBorder(UI.border, lineWidth: 1))
        .overlay(alignment: .bottomTrailing) {
            if !sheet && !l.collapsed { resizeHandle(l, frame: f, container: c, leading: false) }
        }
        .overlay(alignment: .bottomLeading) {
            if !sheet && !l.collapsed { resizeHandle(l, frame: f, container: c, leading: true) }
        }
        .contentShape(shape)
    }

    private func resizeHandle(_ l: AIPanelLayout, frame f: CGRect, container c: CGSize, leading: Bool) -> some View {
        ResizeGrip(leading: leading)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        let start = resizeStart ?? f
                        if resizeStart == nil { resizeStart = f }
                        live = saved.resized(from: start, by: v.translation, leadingHandle: leading, in: c)
                    }
                    .onEnded { _ in
                        if let live { raw = live.encoded }
                        live = nil; resizeStart = nil
                    })
    }
}

private struct ResizeGrip: View {
    let leading: Bool
    @State private var hover = false

    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for k in [5.0, 9.0] {
                if leading {
                    p.move(to: CGPoint(x: 3, y: size.height - 3 - k));
                    p.addLine(to: CGPoint(x: 3 + k, y: size.height - 3))
                } else {
                    p.move(to: CGPoint(x: size.width - 3, y: size.height - 3 - k));
                    p.addLine(to: CGPoint(x: size.width - 3 - k, y: size.height - 3))
                }
            }
            ctx.stroke(
                p, with: .color(hover ? UI.label2 : UI.faint), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
        .frame(width: 18, height: 18)
        .hitArea()
        .onHover { hover = $0 }
        .resizeCursor(leading ? .bottomLeading : .bottomTrailing)
        .help("Drag to resize")
    }
}

private extension View {
    @ViewBuilder func resizeCursor(_ corner: UnitPoint) -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.frameResize(position: corner == .bottomLeading ? .bottomLeading : .bottomTrailing))
        } else {
            cursor(.crosshair)
        }
    }
}

struct AIPillFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}
