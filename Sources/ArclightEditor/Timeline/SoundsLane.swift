import AppKit
import ArclightCore
import SwiftUI

struct SoundsLaneHeader: View {
    let doc: EditorDocument

    var body: some View {
        let sounds = doc.scene.sounds ?? []
        let missing = sounds.count - doc.soundRows().count
        let layered = sounds.contains { $0.minimumIntensity == .balanced || $0.minimumIntensity == .full }
        let allMuted = !sounds.isEmpty && sounds.allSatisfy { $0.mute == true }
        let rows = doc.soundRowCount
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IconButton(
                    symbol: doc.timelineUI.soundsCollapsed ? "chevron.right" : "chevron.down",
                    help: "Show or hide sound clips"
                ) {
                    doc.timelineUI.soundsCollapsed.toggle()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(layered ? "Sounds · " + (doc.scene.soundIntensity ?? .full).rawValue.capitalized : "Sounds")
                        .font(
                            UI.small
                        ).foregroundStyle(UI.text).lineLimit(1)
                    Text(
                        missing > 0
                            ? "\(missing) file\(missing == 1 ? "" : "s") not found"
                            : "\(sounds.count) clip\(sounds.count == 1 ? "" : "s")"
                                + (rows > 1 ? " · \(rows) rows" : "")
                    )
                    .font(UI.monoSmall).foregroundStyle(UI.faint).lineLimit(1)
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
            .frame(height: TL.soundsRowH + (doc.timelineUI.soundsCollapsed ? 4 : 0))
            if !doc.timelineUI.soundsCollapsed {
                let grouped = Dictionary(grouping: doc.soundRows(), by: \.row)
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
        let rows = (items.map(\.row).max() ?? 0) + 1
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
            let ex = map.x(doc.scene.duration)
            TimelineInk.drawPastEnd(ctx, size, endX: ex)
            TimelineInk.drawEndLine(ctx, size, endX: ex)
            for m in doc.scene.markers ?? [] {
                ctx.fill(
                    Path(TimelineInk.lineRect(map.x(m.t), width: 1, height: size.height)),
                    with: .color(MarkerStyle.color(m).opacity(0.3)))
            }
        }
        .frame(width: width, height: TL.soundsH(rows: rows))
        .onReceive(NotificationCenter.default.publisher(for: AudioFileCache.loaded)) { _ in loads += 1 }
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map))
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard dragId == nil else { return }
            if case .active(let p) = phase {
                hoverId = hit(p, items, rows, map)?.id
            } else {
                hoverId = nil
            }
        }
        .cursor(dragId != nil && press.dragging ? .closedHand : hoverId != nil ? .pointingHand : .arrow)
        .timelineContext(at: { point in
            hit(point, items, rows, map)?.id.map { ($0, map.t(point.x)) }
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
                .onChanged { g in changed(g, items, rows, map) }
                .onEnded { _ in ended() })
    }

    private func hit(_ p: CGPoint, _ items: [EditorDocument.SoundRow], _ rows: Int, _ map: TimeMap) -> AudioRef? {
        items.last { Self.box($0.clip, row: $0.row, map).insetBy(dx: -3, dy: -1).contains(p) }?.ref
    }

    private func changed(_ g: DragGesture.Value, _ items: [EditorDocument.SoundRow], _ rows: Int, _ map: TimeMap) {
        let tol = map.snapTolerance
        if dragId == nil && !scrubbing {
            press.begin()
            if let r = hit(g.startLocation, items, rows, map), let id = r.id {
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
        let dt = Double(g.translation.width / map.pps)
        let anchor = trim.map { leading ? $0.start : $0.end } ?? baseOffset
        let s =
            NSEvent.modifierFlags.contains(.option)
            ? anchor + dt : doc.snapTime(anchor + dt, tolerance: tol, exclude: [anchor])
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
            with: .color(picked ? UI.accent.opacity(0.28) : (muted ? UI.field : UI.raised)))
        if let peaks, !peaks.isEmpty, c.fileDuration > 0, box.width > 4 {
            var wave = Path()
            let mid = box.midY, half = box.height / 2 - 1
            var x = floor(max(0, box.minX))
            let n = Double(peaks.count)
            let map = TimeMap.Linear(x0: box.minX, t0: c.start, pps: box.width / max(1e-6, c.end - c.start))
            while x < min(width, box.maxX) {
                let fa = c.filePosition(at: map.t(x)), fb = c.filePosition(at: map.t(x + 1))
                let ia = max(0, Int(fa / c.fileDuration * n)), ib = min(peaks.count - 1, Int(fb / c.fileDuration * n))
                if ia <= ib, ia < peaks.count {
                    var pk: Float = 0
                    for i in ia...ib { pk = max(pk, peaks[i]) }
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
            with: .color(picked ? UI.accent : (selected ? UI.text.opacity(0.8) : UI.fieldBorder)),
            lineWidth: picked ? 1.5 : 1)
        if (picked || selected) && box.width >= 28 {
            for x in [box.minX + 2, box.maxX - 4] {
                ctx.fill(Path(CGRect(x: x, y: box.midY - 5, width: 2, height: 10)), with: .color(UI.text))
            }
        }
        if box.width > 24 {
            var ctx = ctx
            ctx.clip(to: Path(box.insetBy(dx: 3, dy: 1)))
            ctx.draw(
                Text(ref.id ?? (ref.src as NSString).lastPathComponent).font(.system(size: 9, weight: .medium))
                    .foregroundColor(UI.label2),
                at: CGPoint(x: max(box.minX, 0) + 4, y: box.minY + 6), anchor: .leading)
        }
    }
}

extension TimeMap {
    struct Linear {
        let x0: CGFloat, t0: Double, pps: CGFloat
        func t(_ x: CGFloat) -> Double { t0 + Double((x - x0) / pps) }
    }
}

extension EditorDocument {
    struct SoundRow { let ref: AudioRef; let clip: AudioClip; let peaks: [Float]?; let row: Int }

    func soundRows(onLoad: @escaping () -> Void = {}) -> [SoundRow] {
        let key = LaneMemo.key(scene.sounds ?? [], duration: scene.duration, assets: assets)
        if let m = laneMemo.sounds[scene.id], m.key == key { return m.value }
        let rows = buildSoundRows(onLoad: onLoad)
        if laneMemo.sounds.count > 16 { laneMemo.sounds.removeAll() }
        laneMemo.sounds[scene.id] = (key, rows)
        return rows
    }

    private func buildSoundRows(onLoad: @escaping () -> Void) -> [SoundRow] {
        var placed: [(AudioRef, AudioClip, AudioFileCache.Entry)] = []
        for r in scene.sounds ?? [] {
            if let (c, e) = soundClip(r, onLoad: onLoad) { placed.append((r, c, e)) }
        }
        let order = placed.indices.sorted { (placed[$0].1.start, $0) < (placed[$1].1.start, $1) }
        var rowEnd: [Double] = []
        var rowOf = [Int](repeating: 0, count: placed.count)
        for i in order {
            let c = placed[i].1
            let row = rowEnd.firstIndex { c.start >= $0 - 1e-6 } ?? rowEnd.count
            if row == rowEnd.count { rowEnd.append(c.end) } else { rowEnd[row] = c.end }
            rowOf[i] = row
        }
        return placed.indices.map {
            SoundRow(ref: placed[$0].0, clip: placed[$0].1, peaks: placed[$0].2.peaks, row: rowOf[$0])
        }
    }

    var soundRowCount: Int { (soundRows().map(\.row).max() ?? 0) + 1 }

    func soundClip(_ r: AudioRef, onLoad: @escaping () -> Void = {}) -> (AudioClip, AudioFileCache.Entry)? {
        guard let e = AudioFileCache.shared.entry(SceneAudio.url(r, assets: assets), onLoad: onLoad) else { return nil }
        return (AudioClip(r, fileDuration: e.info.duration, sceneDuration: scene.duration), e)
    }

    func editSounds(_ change: (inout [AudioRef]) -> Void) {
        edit { s in
            var list = s.sounds ?? []
            change(&list)
            s.sounds = list.isEmpty ? nil : list
        }
    }

    func addSound(_ name: String, at t: Double? = nil) {
        let id = SceneOps.uniqueSoundId(name, in: scene.sounds ?? [])
        apply([
            [
                "op": "sound", "id": .string(id), "src": .string(name),
                "offset": .number(((t ?? time) * 1000).rounded() / 1000),
            ]
        ])
        flash("Sound \(id) at \(fmt(t ?? time))s")
    }

    func importSound() {
        guard let u = FilePicker.files([.audio], message: "Choose a sound effect").first else { return }
        do {
            let name = try store.importAsset(from: u)
            guard SceneAudio.info(SceneAudio.url(AudioRef(src: name), assets: assets)) != nil else {
                flash("Can't read \(name) as audio"); return
            }
            addSound(name)
        } catch { flash("Could not import the sound: \(error.localizedDescription)") }
    }
}

private struct SoundActions: View {
    let doc: EditorDocument
    let id: String
    let ref: AudioRef
    let time: Double
    let notes: NotePresenter?
    let dismiss: () -> Void
    @State private var volume = false
    var body: some View {
        PopoverMenuSection(id)
        if volume {
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { volume = false }
            ForEach([2.0, 1.4, 1, 0.7, 0.5, 0.25], id: \.self) { g in
                PopoverMenuRow(title: AudioClip.dB(g), checked: (ref.gain ?? 1) == g) {
                    dismiss()
                    doc.apply([["op": "sound", "id": .string(id), "gain": g == 1 ? .null : .number(g)]])
                }
            }
        } else {
            if !doc.scene.includesSound(ref) { PopoverMenuSection("Excluded at this intensity") }
            if Pref.chatEnabled {
                PopoverMenuRow(title: "Add note…", symbol: "bubble.left") {
                    dismiss()
                    notes?.begin(doc.chat, doc.soundNoteReferences(id, at: time))
                }
                PopoverMenuDivider()
            }
            PopoverMenuRow(
                title: ref.mute == true ? "Unmute" : "Mute",
                symbol: ref.mute == true ? "speaker.wave.2" : "speaker.slash"
            ) {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "mute": ref.mute == true ? .null : true]])
            }
            PopoverMenuRow(
                title: "Volume", symbol: "slider.horizontal.3", trailing: AudioClip.dB(ref.gain ?? 1), hasSubmenu: true
            ) { volume = true }
            PopoverMenuRow(title: "Duplicate at Playhead", symbol: "plus.square.on.square") {
                dismiss(); doc.duplicateSound(id)
            }
            PopoverMenuRow(title: "Move to Playhead", symbol: "arrow.right.to.line") {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "offset": .number(doc.time)]])
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Remove", symbol: "trash", destructive: true) {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "remove": true]])
            }
        }
    }
}
