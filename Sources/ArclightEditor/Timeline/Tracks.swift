import AppKit
import ArclightCore
import SwiftUI

struct TimelineMomentAction: View {
    enum Target { case layer(String), clip(SoundClipKey), passage }
    let doc: EditorDocument
    let target: Target
    let dismiss: () -> Void

    private var label: (detail: String, disabled: Bool) {
        switch target {
        case .layer(let id):
            if doc.isLocked(id) { return ("Unlock the layer first", true) }
            return ("This layer only", false)
        case .clip(let key):
            if key.selectionId == nil { return ("This clip needs a unique ID", true) }
            return ("This clip only", false)
        case .passage:
            return ("Marked passage", false)
        }
    }

    var body: some View {
        if doc.canDirectMoment {
            let resume = doc.moment.needsAttention
            PopoverMenuRow(
                title: resume ? "Return to Moment…" : "Direct a Moment…",
                detail: resume ? "Continue the existing revision" : label.detail,
                symbol: resume ? "rectangle.split.2x1" : "wand.and.stars", disabled: !resume && label.disabled
            ) {
                dismiss()
                // An in-flight revision retains its original selection, even
                // if a context menu was opened on a different layer or clip.
                guard !doc.moment.needsAttention else { doc.openMoment(); return }
                doc.moment.followTimeline()
                switch target {
                case .layer(let id):
                    guard doc.scene.node(id) != nil, !doc.isLocked(id) else { return }
                    doc.multiSelection = []
                    doc.selection = id
                    doc.timelineUI.selectedKeys = []
                    doc.moment.receipt = nil
                    doc.moment.excluded.remove(id)
                    doc.openMoment()
                case .clip(let key):
                    guard doc.soundRef(key) != nil, key.selectionId != nil else { return }
                    doc.openMoment(clip: key)
                case .passage:
                    guard doc.soundStudio.range != nil else { return }
                    doc.moment.receipt = nil
                    doc.openMoment()
                }
            }
        }
    }
}

struct Tracks: View {
    let doc: EditorDocument
    let ui: TimelineUIState
    let rows: [TLRow]
    let width: CGFloat
    var minHeight: CGFloat = 120
    var viewportHeight: CGFloat

    init(doc: EditorDocument, rows: [TLRow], width: CGFloat, minHeight: CGFloat = 120, viewportHeight: CGFloat? = nil) {
        self.doc = doc; self.ui = doc.timelineUI; self.rows = rows; self.width = width; self.minHeight = minHeight
        self.viewportHeight = max(viewportHeight ?? minHeight, minHeight)
    }

    private enum Hit: Equatable { case none, key(Int, Double), bar(Int), edgeIn(Int), edgeOut(Int) }
    private enum Drag {
        case scrub
        case pendingBox
        case box(additive: Bool, base: Set<KeyRef>)
        case keys(grab: Double, refs: Set<KeyRef>, onRelease: Set<KeyRef>?)
        case shift(String), trimIn(String), trimOut(String)
    }
    @State private var drag: Drag?
    @State private var base: Scene?
    @State private var press = PressTracker()
    private var moved: Bool { press.dragging }
    @State private var box: CGRect?
    @State private var hoverCursor = NSCursor.arrow

    @State private var visibleTop: CGFloat = 0

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let d = doc.scene.duration
        let fullH = max(CGFloat(rows.count) * TL.rowH, minHeight)
        let top = min(max(0, visibleTop), max(0, fullH - viewportHeight))
        let canvasH = min(fullH, viewportHeight + TL.rowH)
        ZStack(alignment: .topLeading) {
            Color.clear.frame(width: width, height: fullH)
            Canvas(rendersAsynchronously: true) { ctx, size in
                TrackDrawing(doc: doc, rows: rows, map: map, selected: ui.selectedKeys).draw(ctx, size, top: top)
                if let box {
                    var c = ctx
                    c.translateBy(x: 0, y: -top)
                    c.fill(Path(box), with: .color(TimelineInk.boxFill))
                    c.stroke(
                        Path(box), with: .color(TimelineInk.boxStroke), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
            }
            .frame(width: width, height: canvasH)
            .offset(y: top)
            .allowsHitTesting(false)
            TimelineInk.Playhead(clock: doc.clock, map: map)
                .frame(width: width, height: canvasH)
                .offset(y: top)
        }
        .background(
            GeometryReader { g in
                Color.clear
                    .onAppear { visibleTop = -g.frame(in: .scrollView).minY }
                    .onChange(of: g.frame(in: .scrollView).minY) { _, y in visibleTop = -y }
            }
        )
        .frame(width: width, height: fullH)
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in hover(phase, map: map, d: d) }
        .cursor(hoverCursor)
        .timelineContext(at: { p -> (keys: Set<KeyRef>, layer: String?)? in
            switch hit(p, map: map, d: d) {
            case .key(let i, let k):
                let keys = refs(i, k)
                return (keys.isSubset(of: ui.selectedKeys) ? ui.selectedKeys : keys, nil)
            case .bar(let i), .edgeIn(let i), .edgeOut(let i):
                let id = rows[i].node.id
                return ([], LayerTree.isPinned(id) ? nil : id)
            case .none: return ([], nil)
            }
        }) { item, dismiss in
            if let id = item.layer {
                TimelineMomentAction(doc: doc, target: .layer(id), dismiss: dismiss)
            }
            KeyMenu(doc: doc, keys: item.keys, dismiss: dismiss)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in changed(g, map: map, d: d) }
                .onEnded { _ in ended() })
    }

    private func hit(_ p: CGPoint, map: TimeMap, d: Double) -> Hit {
        let i = Int(floor(p.y / TL.rowH))
        guard i >= 0, i < rows.count else { return .none }
        let r = rows[i], t0 = map.t(p.x)
        if doc.isLocked(r.node.id) { return .none }
        let cy = CGFloat(i) * TL.rowH + TL.rowH / 2
        if abs(p.y - cy) <= max(8, TL.rowH / 2 - 4), let k = TL.keyTimes(r).min(by: { abs($0 - t0) < abs($1 - t0) }),
            abs(map.x(k) - p.x) < 7
        {
            return .key(i, k)
        }
        guard r.prop == nil else { return .none }
        let a = map.x(r.node.start ?? 0), b = map.x(r.node.end ?? d)
        let nearIn = abs(a - p.x) < 5, nearOut = abs(b - p.x) < 5
        if nearIn && nearOut { return p.x < (a + b) / 2 ? .edgeIn(i) : .edgeOut(i) }
        if nearOut { return .edgeOut(i) }
        if nearIn { return .edgeIn(i) }
        return p.x >= a && p.x <= b ? .bar(i) : .none
    }

    private func refs(_ i: Int, _ k: Double) -> Set<KeyRef> {
        KeyEdit.refs(doc.scene, node: rows[i].node.id, prop: rows[i].prop, at: k)
    }

    private func hover(_ phase: HoverPhase, map: TimeMap, d: Double) {
        guard drag == nil else { return }
        var cursor = NSCursor.arrow
        if case .active(let p) = phase {
            switch hit(p, map: map, d: d) {
            case .key: cursor = .pointingHand
            case .edgeIn, .edgeOut: cursor = .resizeLeftRight
            case .bar: cursor = .openHand
            case .none: cursor = NSEvent.modifierFlags.contains(.option) ? .crosshair : .arrow
            }
        }
        if cursor != hoverCursor { hoverCursor = cursor }
    }

    private func begin(_ g: DragGesture.Value, map: TimeMap, d: Double, tol: Double) {
        endEditing()
        press.begin()
        let mods = NSEvent.modifierFlags
        let additive = mods.contains(.shift) || mods.contains(.command)
        let t0 = map.t(g.startLocation.x)
        let h = hit(g.startLocation, map: map, d: d)
        if case .key(let i, let k) = h {
            let hitKeys = refs(i, k)
            var release: Set<KeyRef>?
            if additive {
                if hitKeys.isSubset(of: ui.selectedKeys) {
                    release = ui.selectedKeys.subtracting(hitKeys)
                } else {
                    ui.selectedKeys.formUnion(hitKeys)
                }
            } else {
                if !hitKeys.isSubset(of: ui.selectedKeys) { ui.selectedKeys = hitKeys }
                release = hitKeys
            }
            drag = .keys(grab: k, refs: ui.selectedKeys, onRelease: release)
            hoverCursor = .closedHand
            base = doc.scene; doc.beginGesture()
            return
        }
        if mods.contains(.option) { drag = .box(additive: additive, base: additive ? ui.selectedKeys : []); return }
        if Int(floor(g.startLocation.y / TL.rowH)) >= rows.count { drag = .pendingBox; return }
        if !additive { ui.selectedKeys = [] }
        switch h {
        case .edgeIn(let i): drag = .trimIn(rows[i].node.id); doc.selection = rows[i].node.id
        case .edgeOut(let i): drag = .trimOut(rows[i].node.id); doc.selection = rows[i].node.id
        case .bar(let i): drag = .shift(rows[i].node.id); doc.selection = rows[i].node.id; hoverCursor = .closedHand
        default:
            drag = .scrub
            let i = Int(floor(g.startLocation.y / TL.rowH))
            if i >= 0, i < rows.count, rows[i].prop == nil { doc.selection = rows[i].node.id }
            doc.scrub(to: t0, tolerance: tol)
            return
        }
        base = doc.scene; doc.beginGesture()
    }

    private func changed(_ g: DragGesture.Value, map: TimeMap, d: Double) {
        let tol = map.snapTolerance
        if drag == nil { begin(g, map: map, d: d, tol: tol); return }
        press.update(g.translation)
        let t = map.t(g.location.x)
        switch drag! {
        case .scrub: doc.scrub(to: t, tolerance: tol)
        case .pendingBox:
            if moved {
                drag = .box(
                    additive: NSEvent.modifierFlags.contains(.shift),
                    base: NSEvent.modifierFlags.contains(.shift) ? ui.selectedKeys : [])
            }
        case .box(_, let start):
            let r = CGRect(
                x: min(g.startLocation.x, g.location.x), y: min(g.startLocation.y, g.location.y),
                width: abs(g.location.x - g.startLocation.x), height: abs(g.location.y - g.startLocation.y))
            box = r
            ui.selectedKeys = start.union(keys(in: r, map: map))
        case .shift(let id):
            guard moved, let base, let n = base.node(id) else { return }
            let st0 = n.start ?? 0
            let st = doc.snapTime(st0 + Double(g.translation.width / map.pps), tolerance: tol, exclude: [st0])
            let q = st - st0
            doc.edit { s in
                s = base
                guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { return }
                s.nodes[i].start = abs(st) < 1e-9 ? nil : st
                if let e = base.nodes[i].end { s.nodes[i].end = e + q }
            }
        case .trimIn(let id):
            guard moved, let base, let n = base.node(id) else { return }
            let st0 = n.start ?? 0, e = n.end ?? base.duration
            let st = min(max(0, doc.snapTime(t, tolerance: tol, exclude: [st0])), e - 1 / doc.fps)
            let r = TimelineEdit.trimStart(base, id: id, to: st)
            doc.edit { $0 = r.scene }
            if r.usesExpressions, !ui.warnedExpr.contains(id) {
                ui.warnedExpr.insert(id)
                doc.flash(
                    "\(n.name ?? id) uses expressions — they keep timing relative to the layer start and don't shift with the trim"
                )
            }
        case .trimOut(let id):
            guard moved, let base, let n = base.node(id) else { return }
            let st = n.start ?? 0
            let e = max(st + 1 / doc.fps, doc.snapTime(t, tolerance: tol, exclude: [n.end ?? base.duration]))
            doc.edit { s in
                s = base
                guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { return }
                s.nodes[i].end = e
            }
        case .keys(let k, let refs, _):
            guard moved, let base else { return }
            let exclude = Set(refs.map { ((KeyEdit.sceneTime(base, $0)) * 1000).rounded() / 1000 } + [k])
            let nk = doc.snapTime(k + Double(g.translation.width / map.pps), tolerance: tol, exclude: exclude)
            let r = KeyEdit.move(base, refs, by: nk - k)
            doc.edit { $0 = r.scene }
            ui.selectedKeys = r.refs
        }
    }

    private func ended() {
        switch drag {
        case .keys(let k, _, let release)? where !moved:
            if let release { ui.selectedKeys = release }
            doc.playing = false
            doc.time = doc.clampedTime(k)
        case .pendingBox?:
            doc.selection = nil
            ui.selectedKeys = []
        default: break
        }
        if base != nil { doc.endGesture() }
        _ = press.end()
        drag = nil; base = nil; box = nil
        hoverCursor = .arrow
    }

    private func keys(in r: CGRect, map: TimeMap) -> Set<KeyRef> {
        guard r.width > 0 || r.height > 0 else { return [] }
        let range = map.t(r.minX)...map.t(r.maxX)
        let locks = LayerLocks(doc.scene)
        var out = Set<KeyRef>()
        for (i, row) in rows.enumerated() {
            let cy = CGFloat(i) * TL.rowH + TL.rowH / 2
            guard cy >= r.minY - 4, cy <= r.maxY + 4, !locks.contains(row.node.id) else { continue }
            out.formUnion(KeyEdit.refs(doc.scene, node: row.node.id, prop: row.prop, in: range))
        }
        return out
    }
}
