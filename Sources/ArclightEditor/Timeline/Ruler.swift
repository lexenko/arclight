import AppKit
import ArclightCore
import SwiftUI

struct Ruler: View {
    let doc: EditorDocument
    let width: CGFloat
    var isSoundStudio = false

    enum Drag: Equatable { case scrub, end, marker(String, Double), work(Double), aiRange(Double) }
    @State var drag: Drag?
    @State private var press = PressTracker()
    private var moved: Bool { press.dragging }
    @State var hoverEnd = false
    @State var hoverMarker: String?
    @State var renaming: String?
    @State private var renameText = ""
    @State private var lastClick: (name: String, at: Date)?
    @FocusState private var renameFocused: Bool

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let d = doc.scene.duration
        Canvas { ctx, size in
            drawRuler(ctx, size, map)
            if let w = doc.workArea { drawWorkArea(ctx, size, map, w) }
            if isSoundStudio, let r = doc.soundStudio.range { drawAIRange(ctx, size, map, r.closedRange) }
            drawEnd(ctx, size, map, d)
            drawMarkers(ctx, size, map)
        }
        .frame(width: width, height: TL.rulerH)
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map, head: true))
        .overlay(alignment: .topLeading) { renameField(map) }
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { p in
            if case .active(let pt) = p {
                let m = markerHit(pt, map)
                if m != hoverMarker { hoverMarker = m }
                let e = m == nil && endHit(pt, map, d)
                if e != hoverEnd { hoverEnd = e }
            } else {
                hoverEnd = false; hoverMarker = nil
            }
        }
        .cursor(hoverMarker != nil ? .openHand : .resizeLeftRight)
        .help(help(d))
        .timelineContext(at: { point in Optional(point) }) { point, dismiss in
            menu(markerHit(point, map), dismiss)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in changed(g, map, d) }
                .onEnded { _ in ended() })
    }

    static let endFont = Font.system(size: 8.5, weight: .bold)

    private func markerHit(_ p: CGPoint, _ map: TimeMap) -> String? {
        guard p.y <= TL.markerBandH + 2 else { return nil }
        let ms = doc.scene.markers ?? []
        return ms.filter { p.x >= map.x($0.t) - 4 && p.x <= map.x($0.t) + 40 }
            .min { abs(map.x($0.t) - p.x) < abs(map.x($1.t) - p.x) }?.name
    }

    private func endHit(_ p: CGPoint, _ map: TimeMap, _ d: Double) -> Bool {
        let ex = map.x(d)
        return p.x >= ex - 4 && p.x <= ex + 30 && p.y > TL.markerBandH - 2
    }

    private func help(_ d: Double) -> String {
        if let m = hoverMarker, let mk = doc.scene.marker(m) {
            return
                "\(m) at \(fmt((mk.t * 1000).rounded() / 1000))s — drag to move, double-click to rename, right-click for more. Expressions: \(MarkerEdit.expression(m))"
        }
        if hoverEnd {
            return "Scene end (\(fmt(d))s) — drag to change the duration; it snaps to keys, markers and the playhead"
        }
        return
            "Click or drag to move the playhead (past END the viewer shows the last frame) · drag END to change the length · ⌥-drag sets the loop work area · M adds a marker"
    }

    private func changed(_ g: DragGesture.Value, _ map: TimeMap, _ d: Double) {
        let tol = map.snapTolerance
        let t = map.t(g.location.x)
        if drag == nil {
            endEditing()
            commitRename()
            press.begin()
            let t0 = map.t(g.startLocation.x)
            if NSEvent.modifierFlags.contains(.option) {
                drag = .work(doc.snapTime(t0, tolerance: tol))
            } else if isSoundStudio && NSEvent.modifierFlags.contains(.shift) {
                drag = .aiRange(max(0, min(d, doc.snapTime(t0, tolerance: tol))))
            } else if let m = markerHit(g.startLocation, map), let mk = doc.scene.marker(m) {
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
        case .aiRange(let a):
            guard moved else { return }
            let b = max(0, min(d, doc.snapTime(t, tolerance: tol)))
            if abs(b - a) >= 1 / doc.fps { doc.setSoundRange(from: a, to: b) }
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
        case .aiRange?:
            if !wasDrag {
                doc.clearSoundRange(); doc.flash("AI range cleared")
            } else if let r = doc.soundStudio.range {
                doc.flash(
                    "AI range \(TransportBar.timecode(r.startSeconds))–\(TransportBar.timecode(r.endSeconds))")
            }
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
                    }.buttonStyle(.plain).help(c.name).accessibilityLabel(c.name)
                }
                Button("Default") {
                    dismiss(); doc.updateMarker(name, color: .some(nil))
                }
                .font(UI.small).buttonStyle(.plain).disabled(m.color == nil)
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
