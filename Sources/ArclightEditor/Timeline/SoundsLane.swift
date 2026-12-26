import AppKit
import ArclightCore
import SwiftUI

struct SoundsLaneHeader: View {
    let doc: EditorDocument

    var body: some View {
        let sounds = doc.scene.sounds ?? []
        let items = doc.soundRows()
        let missing = sounds.count - items.count
        let layered = sounds.contains { $0.minimumIntensity == .balanced || $0.minimumIntensity == .full }
        let allMuted = !sounds.isEmpty && sounds.allSatisfy { $0.mute == true }
        let rows = items.laneCount
        let summary: String = {
            if missing > 0 { return "\(missing) file\(missing == 1 ? "" : "s") not found" }
            if rows > 1 && rows == sounds.count { return "\(rows) stacked clips" }
            return "\(sounds.count) clip\(sounds.count == 1 ? "" : "s")" + (rows > 1 ? " · \(rows) rows" : "")
        }()
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IconButton(
                    symbol: doc.motionSoundsCollapsed ? "chevron.right" : "chevron.down",
                    help: doc.motionSoundsCollapsed ? "Show individual clips" : "Collapse to a single waveform"
                ) {
                    doc.motionSoundsCollapsed.toggle()
                }
                .accessibilityLabel("Sound clips")
                .accessibilityValue(doc.motionSoundsCollapsed ? "Collapsed" : "Expanded")
                VStack(alignment: .leading, spacing: 1) {
                    Text(layered ? "Sounds · " + (doc.scene.soundIntensity ?? .full).rawValue.capitalized : "Sounds")
                        .font(UI.small.weight(.medium)).foregroundStyle(UI.text).lineLimit(1)
                    Text(summary).font(UI.monoSmall).foregroundStyle(missing > 0 ? UI.warning : UI.dim).lineLimit(1)
                }
                Spacer(minLength: 2)
                if layered {
                    TimelineMenu(title: "Sound intensity", symbol: "slider.horizontal.3") { dismiss in
                        PopoverMenuSection("Sound intensity")
                        ForEach(SoundIntensity.allCases, id: \.self) { level in
                            PopoverMenuRow(
                                title: level.rawValue.capitalized, checked: level == (doc.scene.soundIntensity ?? .full)
                            ) {
                                dismiss()
                                doc.edit(grow: false) { $0.soundIntensity = level }
                            }
                        }
                    }
                    .help("Sound intensity · \((doc.scene.soundIntensity ?? .full).rawValue.capitalized)")
                }
                IconButton(
                    symbol: allMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    help: allMuted
                        ? "All sounds muted. Click to unmute." : "Mute all sounds (editor playback and export)",
                    active: allMuted
                ) {
                    doc.editSounds { list in for i in list.indices { list[i].mute = allMuted ? nil : true } }
                }
                TimelineMenu(title: "Sound actions", symbol: "ellipsis") { dismiss in
                    PopoverMenuRow(title: "Remove all sounds", symbol: "trash", destructive: true) {
                        dismiss()
                        doc.apply([["op": "scene", "sounds": .array([])]])
                    }
                }
            }
            .padding(.leading, 12).padding(.trailing, 6)
            .frame(height: TL.soundsRowH + (doc.motionSoundsCollapsed ? 4 : 0))
            if !doc.motionSoundsCollapsed {
                let grouped = Dictionary(grouping: items, by: \.row)
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { row in
                        SoundRowLabel(doc: doc, clips: grouped[row]?.map(\.ref) ?? [])
                    }
                }.padding(.vertical, 2)
            }
        }
        .background(UI.raised.opacity(0.5))
        .help("Sound effects and extra clips mixed over the scene audio. Drag a clip to move it; right-click for more.")
    }
}

struct SoundsLane: View {
    let doc: EditorDocument
    let width: CGFloat
    @Environment(\.notePresenter) private var notes

    @State private var dragId: String?
    @State private var baseOffset = 0.0
    @State private var trim: AudioClip?
    @State private var leading = false
    @State private var press = PressTracker()
    @State private var scrubbing = false
    @State private var hoverId: String?
    @State private var loads = 0

    private static let pad: CGFloat = 3

    private static func box(_ c: AudioClip, row: Int, _ map: TimeMap) -> CGRect {
        let h = TL.soundsRowH
        let a = map.x(c.start), b = map.x(c.end)
        return CGRect(x: a, y: pad + CGFloat(row) * h, width: max(b - a, 3), height: h - 2)
    }

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let items = doc.soundRows(onLoad: { loads += 1 })
        let rows = items.laneCount
        Canvas { ctx, size in
            _ = loads
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(UI.raised.opacity(0.35)))
            for it in items {
                let b = Self.box(it.clip, row: it.row, map)
                guard b.maxX > 0, b.minX < width else { continue }
                draw(
                    ctx, it.ref, it.clip, it.peaks, b, selected: it.ref.id == dragId || it.ref.id == hoverId,
                    picked: it.ref.id != nil && it.ref.id == doc.selectedSound)
            }
            TimelineInk.drawSoundGuides(ctx, size, scene: doc.scene, map: map, markerOpacity: 0.3)
        }
        .frame(width: width, height: TL.soundsH(rows: rows))
        .onReceive(NotificationCenter.default.publisher(for: AudioFileCache.loaded)) { _ in loads += 1 }
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map))
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard dragId == nil else { return }
            if case .active(let p) = phase {
                hoverId = hit(p, items, map)?.id
            } else {
                hoverId = nil
            }
        }
        .cursor(dragId != nil && press.dragging ? .closedHand : hoverId != nil ? .pointingHand : .arrow)
        .timelineContext(at: { point in
            hit(point, items, map)?.id.map { ($0, map.t(point.x)) }
        }) { selection, dismiss in
            let (id, time) = selection
            if let ref = doc.scene.sound(id) {
                SoundActions(doc: doc, id: id, ref: ref, time: time, notes: notes, dismiss: dismiss)
            }
        }
        .help(
            "Drag to move · drag either end to trim · hold ⌥ to bypass snapping · right-click for more"
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in changed(g, items, map) }
                .onEnded { _ in ended() })
    }

    private func hit(_ p: CGPoint, _ items: [EditorDocument.SoundRow], _ map: TimeMap) -> AudioRef? {
        items.last { Self.box($0.clip, row: $0.row, map).insetBy(dx: -3, dy: -1).contains(p) }?.ref
    }

    private func changed(_ g: DragGesture.Value, _ items: [EditorDocument.SoundRow], _ map: TimeMap) {
        let tol = map.snapTolerance
        if dragId == nil && !scrubbing {
            press.begin()
            if let r = hit(g.startLocation, items, map), let id = r.id {
                // Dragging two previously separate clips into an overlap must
                // not collapse the lane mid-gesture.
                doc.motionSoundsCollapsed = false
                dragId = id
                doc.selection = nil
                doc.multiSelection = []
                doc.selectedSound = id
                baseOffset = r.offset ?? 0
                if let item = items.first(where: { $0.ref.id == id }) {
                    let box = Self.box(item.clip, row: item.row, map)
                    let x = g.startLocation.x
                    leading = x < box.midX
                    if box.width >= 28, abs(x - (leading ? box.minX : box.maxX)) <= 6 {
                        trim = item.clip
                    }
                }
                doc.beginGesture()
            } else {
                scrubbing = true
                doc.selectedSound = nil
                doc.scrub(to: map.t(g.location.x), tolerance: tol)
            }
            return
        }
        press.update(g.translation)
        if scrubbing {
            doc.scrub(to: map.t(g.location.x), tolerance: tol)
            return
        }
        guard press.dragging, let id = dragId else { return }
        let anchor = trim.map { leading ? $0.start : $0.end } ?? baseOffset
        let s = doc.draggedSoundTime(
            from: anchor, by: g.translation.width, map: map, bypassSnap: NSEvent.modifierFlags.contains(.option))
        doc.editSounds { list in
            guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            if let trim {
                list[i].trimEdge(of: trim, leading: leading, to: s, fps: doc.fps)
            } else {
                list[i].offset = abs(s) < 1e-9 ? nil : s
            }
        }
    }

    private func ended() {
        let moved = press.dragging
        _ = press.end()
        if let id = dragId {
            doc.endGesture()
            if moved, let r = doc.scene.sound(id) {
                doc.flash("\(id) at \(fmt(r.offset ?? 0))s")
            } else if !moved {
                doc.selection = nil
                doc.multiSelection = []
                doc.selectedSound = id
            }
        }
        dragId = nil; trim = nil; scrubbing = false
    }

    private func draw(
        _ ctx: GraphicsContext, _ ref: AudioRef, _ c: AudioClip, _ peaks: [Float]?, _ box: CGRect, selected: Bool,
        picked: Bool = false
    ) {
        let muted = ref.mute == true || !doc.scene.includesSound(ref)
        ctx.fill(
            Path(roundedRect: box, cornerRadius: 3),
            with: .color(picked ? UI.focus.opacity(0.20) : (muted ? UI.field : UI.raised)))
        if let peaks, !peaks.isEmpty, c.fileDuration > 0, box.width > 4 {
            var wave = Path()
            let mid = box.midY, half = box.height / 2 - 1
            var x = floor(max(0, box.minX))
            let map = TimeMap.Linear(x0: box.minX, t0: c.start, pps: box.width / max(1e-6, c.end - c.start))
            while x < min(width, box.maxX) {
                let pk = c.waveformPeak(peaks, from: map.t(x), to: map.t(x + 1))
                if pk > 0 {
                    let env = c.envelope(at: map.t(x + 0.5))
                    let h = min(half, CGFloat(Double(pk) * min(env, 2)) * half)
                    if h > 0.25 { wave.addRect(CGRect(x: x, y: mid - h, width: 1, height: h * 2)) }
                }
                x += 1
            }
            ctx.fill(wave, with: .color(muted ? UI.faint : UI.dim))
        }
        ctx.stroke(
            Path(roundedRect: box, cornerRadius: 3),
            with: .color(picked ? UI.focus : (selected ? UI.text.opacity(0.8) : UI.fieldBorder)),
            lineWidth: picked ? 1.5 : 1)
        if (picked || selected) && box.width >= 28 {
            for x in [box.minX + 2, box.maxX - 4] {
                ctx.fill(Path(CGRect(x: x, y: box.midY - 5, width: 2, height: 10)), with: .color(UI.text))
            }
        }
        SoundEnvelopeDrawing.drawTitle(
            ref.id ?? (ref.src as NSString).lastPathComponent, color: muted ? UI.label2 : UI.text,
            in: box, viewWidth: width, context: ctx)
    }
}

private extension TimeMap {
    struct Linear {
        let x0: CGFloat, t0: Double, pps: CGFloat
        func t(_ x: CGFloat) -> Double { t0 + Double((x - x0) / pps) }
    }
}
