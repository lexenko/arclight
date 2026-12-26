import AppKit
import ArclightCore
import SwiftUI

/// A Shift-drag has identical semantics over a clip, a marker or empty space.
/// Publish once on release so moving a handle doesn't rebuild the A/B mix.
enum PassageDrag: Equatable {
    case select(anchor: Double)
    case resize(start: Bool, original: SoundTimelineRange)

    static func selection(at x: CGFloat, doc: EditorDocument, map: TimeMap) -> Self {
        let t = doc.snapTime(map.t(x), tolerance: map.snapTolerance)
        return .select(anchor: max(0, min(doc.scene.duration, t)))
    }

    func update(_ g: DragGesture.Value, doc: EditorDocument, map: TimeMap) {
        guard doc.moment.pinnedPassage == nil else { return }
        let from: Double
        switch self {
        case .select: from = map.t(g.startLocation.x)
        case .resize(let start, let original): from = start ? original.startSeconds : original.endSeconds
        }
        // Use the delta so the edge doesn't jump when grabbed away from its exact frame.
        let raw = from + Double(g.translation.width / map.pps)
        let snapped = doc.snapTime(raw, tolerance: map.snapTolerance)
        let fps = doc.fps
        let cursor = Int((max(0, min(doc.scene.duration, snapped)) * fps).rounded())
        let lo: Int, hi: Int
        switch self {
        case .select(let anchor):
            let initial = Int((anchor * fps).rounded())
            lo = min(initial, cursor)
            hi = max(initial, cursor)
        case .resize(true, let original):
            hi = original.endFrameExclusive
            lo = min(cursor, hi - 1)
        case .resize(false, let original):
            lo = original.startFrame
            hi = max(cursor, lo + 1)
        }
        doc.timelineUI.passageDraft =
            hi > lo ? SoundTimelineRange(startFrame: lo, endFrameExclusive: hi, fps: fps) : nil
    }

    static func commit(_ doc: EditorDocument) {
        guard let draft = doc.timelineUI.passageDraft else { return }
        doc.setSoundRange(frames: draft.startFrame, endExclusive: draft.endFrameExclusive)
        doc.timelineUI.passageDraft = nil
    }
}

struct Ruler: View {
    let doc: EditorDocument
    let width: CGFloat
    var isSoundStudio = false

    enum Drag: Equatable { case scrub, end, marker(String, Double), work(Double), passage(PassageDrag) }
    @State var drag: Drag?
    @State private var press = PressTracker()
    private var moved: Bool { press.dragging }
    @State var hoverEnd = false
    @State var hoverRangeStart: Bool?
    @State var hoverMarker: String?
    @State var renaming: String?
    @State private var renameText = ""
    @State private var lastClick: (name: String, at: Date)?
    @FocusState private var renameFocused: Bool

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let flags = MarkerStyle.flags(doc.scene.markers ?? [], map: map, width: width)
        let d = doc.scene.duration
        let draft = isSoundStudio ? doc.timelineUI.passageDraft : nil
        let range = isSoundStudio ? doc.moment.pinnedPassage ?? draft ?? doc.soundStudio.range : nil
        Canvas { ctx, size in
            drawRuler(ctx, size, map, range)
            if let w = doc.workArea { drawWorkArea(ctx, size, map, w) }
            drawEnd(ctx, size, map, d, range)
            if let range { drawPassage(ctx, size, map, range, drafting: draft != nil) }
            let readout = draft.map { drawReadout(ctx, size, map, $0) }
            drawMarkers(ctx, flags, avoiding: readout)
        }
        .frame(width: width, height: TL.rulerH)
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map, head: true))
        .overlay(alignment: .topLeading) { renameField(map) }
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { p in
            if case .active(let pt) = p {
                let boundary = handleHit(pt, map)
                if boundary != hoverRangeStart { hoverRangeStart = boundary }
                let m = markerHit(pt, flags)
                if m != hoverMarker { hoverMarker = m }
                let e = boundary == nil && m == nil && endHit(pt, map, d)
                if e != hoverEnd { hoverEnd = e }
            } else {
                hoverEnd = false; hoverMarker = nil; hoverRangeStart = nil
            }
        }
        .cursor(hoverMarker != nil ? .openHand : hoverEnd || hoverRangeStart != nil ? .resizeLeftRight : .pointingHand)
        .help(help(d))
        .timelineContext(at: { point in Optional(point) }) { point, dismiss in
            menu(markerHit(point, flags), dismiss)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in changed(g, map, d, flags) }
                .onEnded { _ in ended() }
        )
        .onDisappear { if case .passage = drag { doc.timelineUI.passageDraft = nil } }
        .accessibilityRepresentation {
            Slider(
                value: Binding(
                    get: { min(doc.time, d) },
                    set: {
                        doc.playing = false; doc.time = $0
                    }),
                in: 0...d, step: 1 / doc.fps
            ) { Text("Playhead") }
            .accessibilityValue(TransportBar.timecode(doc.time))
            if let range, doc.moment.pinnedPassage == nil {
                Stepper(
                    "Passage in",
                    value: Binding(
                        get: { range.startFrame },
                        set: {
                            doc.setSoundRange(frames: $0, endExclusive: range.endFrameExclusive)
                        }), in: 0...(range.endFrameExclusive - 1))
                Stepper(
                    "Passage out",
                    value: Binding(
                        get: { range.endFrameExclusive },
                        set: {
                            doc.setSoundRange(frames: range.startFrame, endExclusive: $0)
                        }), in: (range.startFrame + 1)...max(range.endFrameExclusive, Int((d * doc.fps).rounded())))
            }
            ForEach(doc.scene.markers ?? [], id: \.name) { marker in
                Button(marker.name) {
                    doc.playing = false; doc.time = doc.clampedTime(marker.t); doc.followPlayhead()
                }
                .accessibilityValue(TransportBar.timecode(marker.t))
            }
        }
    }

    static let endFont = Font.system(size: 9.5, weight: .semibold)

    private func handleHit(_ p: CGPoint, _ map: TimeMap) -> Bool? {
        guard isSoundStudio, doc.moment.pinnedPassage == nil, p.y >= TL.markerBandH, let range = doc.soundStudio.range
        else { return nil }
        let a = map.x(range.startSeconds), b = map.x(range.endSeconds)
        if p.x < (a + b) / 2 { return (a - 11...a + 5).contains(p.x) ? true : nil }
        return (b - 5...b + 11).contains(p.x) ? false : nil
    }

    private func markerHit(_ p: CGPoint, _ flags: [MarkerStyle.Flag]) -> String? {
        guard p.y < TL.markerBandH else { return nil }
        return flags.last { $0.rect.insetBy(dx: -3, dy: -1).contains(p) }?.marker.name
    }

    private func endHit(_ p: CGPoint, _ map: TimeMap, _ d: Double) -> Bool {
        let ex = map.x(d)
        guard (0...width).contains(ex) else { return false }
        let range = isSoundStudio ? doc.moment.pinnedPassage ?? doc.soundStudio.range : nil
        let tab = endTabX(ex, width: width, map: map, range: range)
        return (abs(p.x - ex) < 4 || (tab...tab + 30).contains(p.x)) && p.y >= TL.markerBandH
    }

    private func help(_ d: Double) -> String {
        if let start = hoverRangeStart { return start ? "Drag to adjust passage in" : "Drag to adjust passage out" }
        if let m = hoverMarker, let mk = doc.scene.marker(m) {
            return
                "\(m) at \(fmt((mk.t * 1000).rounded() / 1000))s — drag to move, double-click to rename, right-click for more. Expressions: \(MarkerEdit.expression(m))"
        }
        if hoverEnd {
            return "Scene end (\(fmt(d))s) — drag to change the duration; it snaps to keys, markers and the playhead"
        }
        if doc.moment.pinnedPassage != nil {
            return "The passage stays fixed during review. Drag to scrub."
        }
        if isSoundStudio {
            return
                "Drag to scrub · Shift-drag to select a passage · I / O mark its edges · ⌥-drag sets the playback loop"
        }
        return
            "Click or drag to move the playhead (past END the viewer shows the last frame) · drag END to change the length · ⌥-drag sets the loop work area · M adds a marker"
    }

    private func changed(_ g: DragGesture.Value, _ map: TimeMap, _ d: Double, _ flags: [MarkerStyle.Flag]) {
        let tol = map.snapTolerance
        let t = map.t(g.location.x)
        if drag == nil {
            endEditing()
            commitRename()
            press.begin()
            let t0 = map.t(g.startLocation.x)
            let mods = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if isSoundStudio && mods.contains(.shift) {
                drag = .passage(.selection(at: g.startLocation.x, doc: doc, map: map))
            } else if mods.contains(.option) {
                drag = .work(doc.snapTime(t0, tolerance: tol))
            } else if let start = handleHit(g.startLocation, map), let range = doc.soundStudio.range {
                drag = .passage(.resize(start: start, original: range))
            } else if let m = markerHit(g.startLocation, flags), let mk = doc.scene.marker(m) {
                drag = .marker(m, mk.t); doc.beginGesture()
            } else if endHit(g.startLocation, map, d) {
                drag = .end; doc.beginGesture()
            } else {
                drag = .scrub
            }
            doc.playing = false
        }
        press.update(g.translation)
        switch drag! {
        case .scrub:
            doc.scrub(to: t, tolerance: tol)
        case .end:
            guard moved else { return }
            doc.setDuration(doc.snapTime(t, tolerance: tol, exclude: [d]))
        case .marker(let name, let t0):
            guard moved, let m = doc.scene.marker(name) else { return }
            let nt = max(
                0, doc.snapTime(t0 + Double(g.translation.width / map.pps), tolerance: tol, exclude: [t0, m.t]))
            if nt != m.t { doc.updateMarker(name, t: nt) }
        case .work(let a):
            guard moved else { return }
            let b = max(0, doc.snapTime(t, tolerance: tol))
            if abs(b - a) >= 1 / doc.fps { doc.workArea = min(a, b)...max(a, b) }
        case .passage(let gesture):
            if moved { gesture.update(g, doc: doc, map: map) }
        }
    }

    private func ended() {
        let wasDrag = moved
        _ = press.end()
        switch drag {
        case .end?:
            doc.endGesture()
            if wasDrag { doc.flash("Duration \(fmt(doc.scene.duration))s") } else { doc.time = doc.scene.duration }
        case .marker(let name, _)?:
            doc.endGesture()
            if !wasDrag {
                if let lc = lastClick, lc.name == name, Date().timeIntervalSince(lc.at) < NSEvent.doubleClickInterval {
                    startRename(name); lastClick = nil
                } else {
                    lastClick = (name, Date())
                    if let m = doc.scene.marker(name) { doc.time = doc.clampedTime(m.t) }
                }
            }
        case .work?:
            if !wasDrag {
                doc.workArea = nil; doc.flash("Work area cleared")
            } else if let w = doc.workArea {
                doc.flash(
                    "Work area \(fmt((w.lowerBound * 100).rounded() / 100))–\(fmt((w.upperBound * 100).rounded() / 100))s"
                )
            }
        case .passage?:
            PassageDrag.commit(doc)
        default: break
        }
        drag = nil
    }

    private func startRename(_ name: String) {
        renameText = name
        renaming = name
        DispatchQueue.main.async { renameFocused = true }
    }

    private func commitRename() {
        guard let old = renaming else { return }
        renaming = nil
        let n = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty, n != old { doc.updateMarker(old, rename: n) }
    }

    @ViewBuilder private func renameField(_ map: TimeMap) -> some View {
        if let name = renaming, let m = doc.scene.marker(name) {
            TextField("Marker name", text: $renameText)
                .textFieldStyle(.plain).font(MarkerStyle.font).foregroundStyle(UI.text)
                .focused($renameFocused)
                .onSubmit { commitRename() }
                .onExitCommand { renaming = nil }
                .onChange(of: renameFocused) { _, f in if !f { commitRename() } }
                .padding(.horizontal, 4).frame(width: 140, height: TL.markerBandH + 2)
                .background(RoundedRectangle(cornerRadius: 3).fill(UI.field))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(MarkerStyle.color(m), lineWidth: 1))
                .offset(x: min(max(0, map.x(m.t)), max(0, width - 140)), y: 0)
        }
    }

    @ViewBuilder private func menu(_ marker: String?, _ dismiss: @escaping () -> Void) -> some View {
        if isSoundStudio, doc.soundStudio.range != nil {
            TimelineMomentAction(doc: doc, target: .passage, dismiss: dismiss)
        }
        if let name = marker, let m = doc.scene.marker(name) {
            PopoverMenuRow(title: "Rename…", symbol: "pencil") {
                dismiss(); startRename(name)
            }
            HStack(spacing: 5) {
                ForEach(MarkerEdit.colors, id: \.hex) { c in
                    Button {
                        dismiss(); doc.updateMarker(name, color: .some(c.hex))
                    } label: {
                        Circle().fill(Color(arclight: .string(c.hex)) ?? UI.text).frame(width: 16, height: 16)
                            .overlay { if c.hex == m.color { Circle().strokeBorder(UI.text, lineWidth: 2) } }
                    }.buttonStyle(.plain).cursor(.pointingHand).help(c.name).accessibilityLabel(c.name)
                }
                Button("Default") {
                    dismiss(); doc.updateMarker(name, color: .some(nil))
                }
                .font(UI.small).buttonStyle(.plain).cursor(.pointingHand).disabled(m.color == nil)
            }.padding(8)
            PopoverMenuRow(title: "Copy \(MarkerEdit.expression(name))", symbol: "doc.on.doc") {
                dismiss()
                NSPasteboard.general.copyText(MarkerEdit.expression(name))
                doc.flash("Copied \(MarkerEdit.expression(name))")
            }
            PopoverMenuRow(title: "Move Playhead Here", symbol: "arrow.right.to.line") {
                dismiss(); doc.time = doc.clampedTime(m.t)
            }
            if isSoundStudio {
                PopoverMenuDivider()
                SoundAIActionMenu(doc: doc, target: doc.makeSoundTimelineTarget(at: m.t, marker: m), dismiss: dismiss)
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Delete Marker", symbol: "trash", destructive: true) {
                dismiss(); doc.removeMarker(name)
            }
        } else {
            if isSoundStudio, doc.soundStudio.range != nil, doc.moment.pinnedPassage == nil {
                PopoverMenuRow(title: "Loop passage", symbol: "repeat") {
                    dismiss(); doc.loopSoundRange()
                }
                PopoverMenuRow(title: "Clear passage", symbol: "xmark", trailing: "⌥X") {
                    dismiss(); doc.clearSoundRange()
                }
                PopoverMenuDivider()
            }
            PopoverMenuRow(title: "Add Marker at Playhead", symbol: "bookmark", trailing: "M") {
                dismiss(); doc.addMarkerAtPlayhead()
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: doc.loopEnabled ? "Turn Loop Off" : "Turn Loop On", symbol: "repeat", trailing: "⌘L")
            {
                dismiss(); doc.toggleLoop()
            }
            PopoverMenuRow(title: "Clear Work Area", symbol: "xmark", disabled: doc.workArea == nil) {
                dismiss(); doc.workArea = nil
            }
        }
    }
}
