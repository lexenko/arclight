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

    func addSound(_ name: String, at t: Double? = nil, role: SoundStemRole? = nil) {
        let id = SceneOps.uniqueSoundId(name, in: scene.sounds ?? [])
        var op: [String: JSONValue] = [
            "op": "sound", "id": .string(id), "src": .string(name),
            "offset": .number(((t ?? time) * 1000).rounded() / 1000),
        ]
        if let role { op["role"] = .string(role.rawValue) }
        apply([.object(op)])
        flash("Sound \(id) at \(fmt(t ?? time))s")
    }

    func importSound(role: SoundStemRole? = nil) {
        guard let u = FilePicker.files([.audio], message: "Choose a sound effect").first else { return }
        do {
            let name = try store.importAsset(from: u)
            guard SceneAudio.info(SceneAudio.url(AudioRef(src: name), assets: assets)) != nil else {
                flash("Can't read \(name) as audio"); return
            }
            addSound(name, role: role)
        } catch { flash("Could not import the sound: \(error.localizedDescription)") }
    }
}

// MARK: - Sound Studio Role-Grouped Stem Headers & Direct On-Clip Tracks

struct SoundStemHeaderColumn: View {
    let doc: EditorDocument
    let layout: SoundStemLayout

    var body: some View {
        VStack(spacing: 0) {
            ForEach(layout.rows) { row in
                SoundStemHeaderRow(doc: doc, row: row)
                    .frame(height: TL.stemRowH)
                    .id(row.role)
                    .overlay(alignment: .top) {
                        if row.yOffset > 0 { Hairline() }
                    }
                ForEach(row.visiblePlacements) { placement in
                    SoundPartHeader(doc: doc, placement: placement)
                        .frame(height: TL.stemLaneH)
                        .id(placement.key)
                }
            }
        }
        .background(UI.panel)
    }
}

private struct SoundPartHeader: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    @State private var hover = false

    var body: some View {
        let p = placement
        let tint = UI.stemTint(p.role)
        let selected = doc.soundClipKey(forSelection: doc.moment.auditionClip ?? doc.selectedSound) == p.key
        let dim = p.isAudiblySuppressed
        let solo = p.key.selectionId != nil && doc.soloSound == p.key.selectionId
        HStack(spacing: 3) {
            Capsule().fill(tint.opacity(dim ? 0.25 : 0.7)).frame(width: 2, height: 19).padding(.trailing, 5)
            Button {
                doc.cueStudioClip(p)
            } label: {
                Text(p.displayName).font(UI.small.weight(selected ? .semibold : .medium))
                    .foregroundStyle(p.isMissingMedia ? UI.warning : selected ? UI.text : dim ? UI.dim : UI.label2)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).cursor(.pointingHand)
                .help("Select \(p.displayName) and go to its first sound" + (p.statusText.map { " · " + $0 } ?? ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            if let part = p.performance {
                Button {
                    doc.openPerformance(p)
                } label: {
                    Text(part.countLabel).font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(dim ? UI.label2 : tint)
                        .frame(minWidth: 51).padding(.horizontal, 4).frame(height: 21)
                        .background(tint.opacity(dim ? 0.04 : 0.11), in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("Edit \(part.countLabel) in \(p.displayName)")
                    .accessibilityLabel("Edit \(part.countLabel) in \(p.displayName)")
            } else if !p.separatedClips.isEmpty {
                Button {
                    doc.splitRecording(p)
                } label: {
                    Label("Split \(p.separatedClips.count)", systemImage: "scissors")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(tint)
                        .frame(minWidth: 58).frame(height: 21)
                        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("Separate \(p.separatedClips.count) sounds at silent gaps. Keeps the recording intact.")
            } else {
                Button {
                    doc.inspectStudioClip(p)
                } label: {
                    Image(systemName: p.isMissingMedia ? "exclamationmark.triangle" : "waveform")
                        .font(UI.small).foregroundStyle(p.isMissingMedia ? UI.warning : tint)
                        .frame(width: 27, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("Inspect this audio clip")
                    .accessibilityLabel("Inspect \(p.displayName)")
            }
            IconButton(
                symbol: p.isMutedByClip ? "speaker.slash.fill" : "speaker.wave.1",
                help: p.isMutedByClip ? "Unmute \(p.displayName)" : "Mute \(p.displayName)", active: p.isMutedByClip
            ) {
                doc.editSoundClip(p.key) { $0.mute = $0.mute == true ? nil : true }
            }
            IconButton(symbol: "headphones", help: solo ? "End solo" : "Solo \(p.displayName)", active: solo) {
                guard let id = p.key.selectionId else { return }
                if !solo { doc.inspectStudioClip(p) }
                doc.toggleClipSolo(id)
            }.disabled(p.key.selectionId == nil)
        }
        .padding(.leading, 21).padding(.trailing, 8)
        .frame(maxHeight: .infinity)
        .background(selected ? tint.opacity(0.14) : hover ? UI.hover : .clear)
        .overlay(alignment: .top) { Hairline().opacity(0.55) }
        .onHover { hover = $0 }
    }
}

struct SoundStemHeaderRow: View {
    let doc: EditorDocument
    let row: SoundStemRow
    @State private var showGainPopover = false
    @State private var gainHover = false
    @State private var showOverflow = false
    @State private var draftDB: Double?

    private var role: SoundStemRole { row.role }
    private var tint: Color { SoundStemStyle.tint(for: role) }
    private var mix: SoundStemMix { doc.stemMix(role) }
    private var soloed: Bool { doc.soundStudio.soloStem == role }

    var body: some View {
        let dimmed = mix.isMuted || (doc.soundStudio.soloStem != nil && !soloed)
        HStack(spacing: 4) {
            Button {
                doc.soundStudio.focusedStem = role
                if row.expanded {
                    doc.soundStudio.expandedStems.remove(role)
                } else if !row.placements.isEmpty {
                    doc.soundStudio.expandedStems.insert(role)
                } else {
                    doc.importSound(role: role)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: row.placements.isEmpty ? "plus" : row.expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(UI.label2).frame(width: 12)
                    Image(systemName: SoundStemStyle.symbol(for: role))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(dimmed ? UI.dim : tint).frame(width: 12)
                    Text(role.title).font(UI.small.weight(.semibold)).foregroundStyle(dimmed ? UI.dim : UI.text)
                }.lineLimit(1).minimumScaleFactor(0.9)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 31).contentShape(Rectangle())
            }.buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityLabel(
                    row.placements.isEmpty
                        ? "Import into \(role.title)" : row.expanded ? "Collapse \(role.title)" : "Expand \(role.title)"
                )
                .help(
                    row.placements.isEmpty
                        ? "Import audio…" : row.expanded ? "Collapse \(role.title)" : "Show all \(role.title) clips")
            if !row.placements.isEmpty {
                Button {
                    showOverflow.toggle()
                } label: {
                    Text("\(row.placements.count)").font(UI.monoSmall).foregroundStyle(UI.label2)
                        .frame(minWidth: 23).frame(height: 21)
                        .background(UI.field, in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .accessibilityLabel("Browse all \(row.placements.count) clips in \(role.title)")
                    .help("Browse \(role.title) clips")
                    .fastPopover(isPresented: $showOverflow, edge: .trailing, align: .leading) {
                        SoundStemOverflowPicker(doc: doc, row: row) { showOverflow = false }
                    }
            }
            StudioStemButton(doc: doc, role: role, control: .mute)
            StudioStemButton(doc: doc, role: role, control: .solo)
            gainButton
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(doc.soundStudio.focusedStem == role ? tint.opacity(0.08) : UI.raised.opacity(0.45))
    }

    private var gainButton: some View {
        let gain = draftDB.map(SoundStemStyle.linear(fromDB:)) ?? mix.effectiveGain
        let active = abs(gain - 1) > 0.01
        let shape = RoundedRectangle(cornerRadius: 5)
        return Button {
            showGainPopover.toggle()
        } label: {
            Text(SoundStemStyle.shortDB(gain)).font(UI.monoSmall)
                .foregroundStyle(active || gainHover ? UI.text : UI.label2)
                .frame(width: 52, height: 26)
                .background(gainHover ? UI.hover : UI.raised, in: shape)
                .overlay(shape.strokeBorder(active ? tint.opacity(0.6) : gainHover ? UI.dim : UI.fieldBorder))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { gainHover = $0 }
        .accessibilityLabel("\(role.title) level")
        .accessibilityValue(AudioClip.dB(gain))
        .help("Adjust \(role.title) level")
        .fastPopover(isPresented: $showGainPopover, edge: .trailing, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(role.title, systemImage: SoundStemStyle.symbol(for: role))
                        .font(UI.small.weight(.semibold)).foregroundStyle(UI.text)
                    Spacer()
                    Text(AudioClip.dB(gain)).font(UI.monoSmall).foregroundStyle(UI.text)
                }
                Slider(
                    value: Binding(
                        get: { draftDB ?? SoundStemStyle.dB(fromLinear: mix.effectiveGain) },
                        set: { v in
                            let db = abs(v) < 0.6 ? 0 : v
                            if draftDB == nil {
                                doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                            } else {
                                draftDB = db
                            }
                        }
                    ),
                    in: -60...12,
                    onEditingChanged: { editing in
                        if editing {
                            draftDB = SoundStemStyle.dB(fromLinear: mix.effectiveGain)
                        } else if let db = draftDB {
                            doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                            draftDB = nil
                        }
                    }
                )
                .accessibilityLabel("\(role.title) stem gain")
                .accessibilityValue(AudioClip.dB(gain))
                HStack {
                    Button("Reset to 0 dB") {
                        draftDB = nil
                        doc.setStemGain(role, gain: nil)
                    }
                    Spacer()
                    Button("Import clip…") {
                        showGainPopover = false
                        doc.importSound(role: role)
                    }
                }.buttonStyle(PillButtonStyle(compact: true))
            }
            .popoverChrome(width: 235)
        }
        .onChange(of: showGainPopover) { _, open in if !open { draftDB = nil } }
    }
}

private struct SoundLaneGesture {
    var key: SoundClipKey
    var hit: SoundClipHit
    var role: SoundStemRole
    var baseRef: AudioRef
    var baseClip: AudioClip
    var baseBox: CGRect
    var readout: String?
}

struct SoundStemTracksView: View {
    private struct StackPick {
        let role: SoundStemRole
        let time: Double
        let cursor: CGPoint?
    }

    let doc: EditorDocument
    let layout: SoundStemLayout
    let width: CGFloat
    @Environment(\.notePresenter) private var notes

    private struct SoundPress {
        let placement: SoundClipPlacement
        let hit: PerformanceGrid.Hit
        let grid: PerformanceGrid
        var draft: PhraseTimeline.Event?
    }

    @State private var eventPress: SoundPress?
    @State private var gestureSession: SoundLaneGesture?
    @State private var press = PressTracker()
    @State private var scrubbing = false
    @State private var passage: PassageDrag?
    @State private var stack: StackPick?
    @State private var showStack = false
    @State private var hoveringStack = false
    @State private var hoverKey: SoundClipKey?
    @State private var hoverHit: SoundClipHit = .none
    @State private var overviewCache = SoundStemOverview.Cache()

    private var selectedKey: SoundClipKey? {
        doc.soundClipKey(forSelection: doc.moment.auditionClip ?? doc.selectedSound)
    }

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let totalH = layout.totalHeight
        let showAutomation = doc.soundStudio.showsAutomation
        let selectedKey = self.selectedKey
        let solo = doc.soundStudio.soloStem
        let passage = doc.moment.pinnedPassage ?? doc.timelineUI.passageDraft ?? doc.soundStudio.range
        let summaries = layout.rows.filter { !$0.placements.isEmpty }.map { row in
            let input = SoundStemOverview(
                placements: row.placements, gain: doc.stemMix(row.role).effectiveGain,
                offset: map.t(0), pixelsPerSecond: map.pps, width: Int(ceil(width)))
            return (row, overviewCache.columns(for: row.role, input: input))
        }

        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(UI.raised.opacity(0.28)))

            // Row bands & dividers.
            for (idx, row) in layout.rows.enumerated() {
                let rowRect = CGRect(x: 0, y: row.yOffset, width: size.width, height: row.height)
                if doc.soundStudio.focusedStem == row.role {
                    ctx.fill(Path(rowRect), with: .color(SoundStemStyle.tint(for: row.role).opacity(0.05)))
                }
                if idx > 0 {
                    ctx.fill(
                        Path(CGRect(x: 0, y: row.yOffset, width: size.width, height: 1)),
                        with: .color(UI.border.opacity(0.85)))
                }
                if row.placements.isEmpty {
                    let room = min(size.width, map.x(doc.scene.duration))
                    guard room > 92 else { continue }
                    ctx.draw(
                        Text("No \(row.role.title.lowercased()) clips")
                            .font(UI.small).foregroundColor(UI.dim),
                        at: CGPoint(x: 14, y: rowRect.midY), anchor: .leading)
                }
            }

            if let passage {
                let a = map.x(passage.startSeconds)
                let b = map.x(passage.endSeconds)
                let rect = CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)
                ctx.fill(Path(rect), with: .color(UI.focus.opacity(0.13)))
            }

            for (row, columns) in summaries {
                SoundStemOverview.draw(
                    ctx, row: row, columns: columns, map: map,
                    selected: selectedKey, dimmed: solo != nil && solo != row.role)
            }

            // Draw clips per role; draw selected clip last so it always sits foremost.
            for row in layout.rows {
                let visible = row.visiblePlacements
                for p in visible {
                    let top = row.headerEnd + CGFloat(p.slot) * TL.stemLaneH
                    ctx.fill(
                        Path(CGRect(x: 0, y: top, width: size.width, height: 1)), with: .color(UI.border.opacity(0.55)))
                    let box = SoundClipGeometry.box(for: p, in: row, map: map)
                    guard box.maxX > -4, box.minX < width + 4 else { continue }
                    let isSelected = p.key == selectedKey || p.key == gestureSession?.key
                    let isHovered = p.key == hoverKey
                    let activeHit = gestureSession?.key == p.key ? gestureSession?.hit : nil
                    let readout = gestureSession?.key == p.key ? gestureSession?.readout : nil
                    SoundEnvelopeDrawing.drawStemClip(
                        ctx, placement: p, box: box, map: map, viewWidth: width,
                        selected: isSelected, hovered: isHovered, activeHit: activeHit,
                        showAutomation: showAutomation, liveReadout: readout,
                        preview: eventPress?.placement.key == p.key ? eventPress?.draft : nil)
                }
            }

            let ex = map.x(doc.scene.duration)
            TimelineInk.drawPastEnd(ctx, size, endX: ex)
            TimelineInk.drawEndLine(ctx, size, endX: ex)
            for m in doc.scene.markers ?? [] {
                ctx.fill(
                    Path(TimelineInk.lineRect(map.x(m.t), width: 1, height: size.height)),
                    with: .color(MarkerStyle.color(m).opacity(0.35)))
            }
            if let passage {
                for t in [passage.startSeconds, passage.endSeconds] {
                    ctx.fill(
                        Path(TimelineInk.lineRect(map.x(t), width: 1.5, height: size.height)),
                        with: .color(UI.focus))
                }
            }
        }
        .frame(width: width, height: totalH)
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map))
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard gestureSession == nil else { return }
            if case .active(let pt) = phase {
                hoveringStack = isStack(at: pt, map: map)
            } else {
                hoveringStack = false
            }
            if case .active(let pt) = phase, let hitInfo = resolveHit(at: pt, map: map) {
                hoverKey = hitInfo.placement.key
                hoverHit = hitInfo.hit
            } else {
                hoverKey = nil
                hoverHit = .none
            }
        }
        .cursor(currentCursor)
        .help(
            hoveringStack
                ? "Click to pick a clip here · Drag to scrub · Shift-drag to select a passage"
                : "Click a note or hit to edit it. Drag it to move. Drag the waveform to move the whole clip. Shift-drag for a passage."
        )
        .fastPopover(isPresented: $showStack, edge: .top, align: .center, cursor: stack?.cursor) {
            if let stack, let row = layout.row(for: stack.role) {
                SoundStemOverflowPicker(doc: doc, row: row, at: stack.time) { showStack = false }
            }
        }
        .timelineContext(at: { point -> (placement: SoundClipPlacement?, role: SoundStemRole, time: Double)? in
            let row = layout.row(atY: point.y)
            let role = row?.role ?? .sfx
            let t = map.t(point.x)
            if let hit = resolveHit(at: point, map: map) {
                return (hit.placement, hit.placement.role, t)
            }
            // The overview is a stack. Never direct an arbitrary clip underneath the pointer.
            if let row, point.y < row.headerEnd {
                let clips = row.placements.filter { $0.containsPlayhead(t) }
                if let p = clips.count == 1 ? clips.first : clips.first(where: { $0.key == selectedKey }) {
                    return (p, role, t)
                }
            }
            return (nil, role, t)
        }) { ctxTarget, dismiss in
            if let p = ctxTarget.placement {
                SoundStudioClipContextMenu(
                    doc: doc, placement: p, time: ctxTarget.time, notes: notes, dismiss: dismiss)
            } else {
                let target = doc.makeSoundTimelineTarget(at: ctxTarget.time, stem: ctxTarget.role)
                if doc.soundStudio.range != nil { TimelineMomentAction(doc: doc, target: .passage, dismiss: dismiss) }
                SoundAIActionMenu(doc: doc, target: target, dismiss: dismiss)
                PopoverMenuDivider()
                PopoverMenuRow(title: "Import into \(ctxTarget.role.title)…", symbol: "plus") {
                    dismiss()
                    doc.importSound(role: ctxTarget.role)
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in handleDragChanged(g, map: map) }
                .onEnded { _ in handleDragEnded() }
        )
        .onDisappear { cancelGestureIfNeeded() }
    }

    private var currentCursor: NSCursor {
        if passage != nil { return .crosshair }
        if hoveringStack { return .pointingHand }
        if let g = gestureSession, press.dragging {
            switch g.hit {
            case .gain: return .resizeUpDown
            case .fadeIn, .fadeOut, .trimIn, .trimOut: return .resizeLeftRight
            case .body: return .closedHand
            case .none: return .arrow
            }
        }
        switch hoverHit {
        case .gain: return .resizeUpDown
        case .fadeIn, .fadeOut, .trimIn, .trimOut: return .resizeLeftRight
        case .body: return .pointingHand
        case .none: return .arrow
        }
    }

    private func isStack(at point: CGPoint, map: TimeMap) -> Bool {
        guard let row = layout.row(atY: point.y), point.y < row.headerEnd else { return false }
        let time = map.t(point.x)
        return row.placements.contains { $0.containsPlayhead(time) }
    }

    private func resolveHit(
        at point: CGPoint, map: TimeMap
    ) -> (placement: SoundClipPlacement, box: CGRect, hit: SoundClipHit)? {
        guard let row = layout.row(atY: point.y) else { return nil }
        guard let p = row.lane(atY: point.y) else { return nil }
        let box = SoundClipGeometry.box(for: p, in: row, map: map)
        let showHandles = p.key == selectedKey || p.key == hoverKey
        let hit = SoundClipGeometry.hitTest(point, placement: p, box: box, map: map, showHandles: showHandles)
        return hit == .none ? nil : (p, box, hit)
    }

    private func handleDragChanged(_ g: DragGesture.Value, map: TimeMap) {
        let tol = map.snapTolerance
        if !press.isPressed {
            press.begin()
            stack = nil
            endEditing()
            if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift) {
                passage = .selection(at: g.startLocation.x, doc: doc, map: map)
                return
            }
            if let row = layout.row(atY: g.startLocation.y) {
                doc.soundStudio.focusedStem = row.role
                if isStack(at: g.startLocation, map: map) {
                    let event = NSApp.currentEvent
                    let cursor = event.flatMap { $0.window?.convertPoint(toScreen: $0.locationInWindow) }
                    stack = StackPick(role: row.role, time: map.t(g.startLocation.x), cursor: cursor)
                    return
                }
            }
            if let hitInfo = resolveHit(at: g.startLocation, map: map) {
                let p = hitInfo.placement
                if let grid = p.grid(in: hitInfo.box, map: map), grid.rect.contains(g.startLocation),
                    let hit = grid.hit(g.startLocation)
                {
                    eventPress = SoundPress(placement: p, hit: hit, grid: grid)
                    return
                }
                doc.inspectStudioClip(p, reveal: false)
                gestureSession = SoundLaneGesture(
                    key: hitInfo.placement.key,
                    hit: hitInfo.hit,
                    role: hitInfo.placement.role,
                    baseRef: hitInfo.placement.ref,
                    baseClip: hitInfo.placement.clip,
                    baseBox: hitInfo.box,
                    readout: nil)
                doc.beginGesture()
            } else {
                scrubbing = true
                doc.scrub(to: map.t(g.location.x), tolerance: tol)
            }
            return
        }

        press.update(g.translation)

        if let passage {
            guard press.dragging else { return }
            doc.playing = false
            passage.update(g, doc: doc, map: map)
            return
        }
        if let event = eventPress {
            if press.dragging {
                eventPress?.draft = event.grid.drag(
                    event.hit, by: g.translation, fps: doc.fps,
                    snap: doc.snapping && !NSEvent.modifierFlags.contains(.option))
            }
            return
        }
        if stack != nil && press.dragging {
            stack = nil
            scrubbing = true
        }
        if scrubbing {
            doc.scrub(to: map.t(g.location.x), tolerance: tol)
            return
        }
        guard press.dragging, var session = gestureSession else { return }

        let bypassSnap = NSEvent.modifierFlags.contains(.option)
        let dt = Double(g.translation.width / map.pps)
        let baseClip = session.baseClip

        switch session.hit {
        case .body:
            let target = baseClip.start + dt
            let snapped = bypassSnap ? target : doc.snapTime(target, tolerance: tol, exclude: [baseClip.start])
            let clean = (snapped * 1e6).rounded() / 1e6
            session.readout = TransportBar.timecode(max(0, clean))
            gestureSession = session
            if let updatedKey = doc.editSoundClip(
                session.key, grow: true,
                { ref in
                    ref.offset = abs(clean) < 1e-9 ? nil : clean
                })
            {
                gestureSession?.key = updatedKey
            }

        case .gain:
            let y0 = SoundClipGeometry.gainY(baseClip.gain, in: session.baseBox) + g.translation.height
            var gain = SoundClipGeometry.gain(atY: y0, in: session.baseBox)
            if abs(gain - 1.0) < 0.045 { gain = 1.0 }  // 0 dB unity detent
            if gain < 0.002 { gain = 0.0 }  // -∞ stop
            gain = (gain * 1000).rounded() / 1000
            session.readout = AudioClip.dB(gain)
            gestureSession = session
            if let updatedKey = doc.editSoundClip(
                session.key, grow: false,
                { ref in
                    ref.gain = abs(gain - 1.0) < 1e-6 ? nil : gain
                })
            {
                gestureSession?.key = updatedKey
            }

        case .fadeIn:
            let raw = map.t(g.location.x) - baseClip.audibleStart
            let span = max(0, baseClip.audibleEnd - baseClip.audibleStart)
            let clamped = min(max(0, raw), span)
            let val = bypassSnap ? (clamped * 1000).rounded() / 1000 : (clamped * doc.fps).rounded() / doc.fps
            session.readout = "In \(Int((val * 1000).rounded())) ms"
            gestureSession = session
            if let updatedKey = doc.editSoundClip(
                session.key, grow: false,
                { ref in
                    ref.fadeIn = val < 1e-6 ? nil : val
                })
            {
                gestureSession?.key = updatedKey
            }

        case .fadeOut:
            let raw = baseClip.audibleEnd - map.t(g.location.x)
            let span = max(0, baseClip.audibleEnd - baseClip.audibleStart)
            let clamped = min(max(0, raw), span)
            let val = bypassSnap ? (clamped * 1000).rounded() / 1000 : (clamped * doc.fps).rounded() / doc.fps
            session.readout = "Out \(Int((val * 1000).rounded())) ms"
            gestureSession = session
            if let updatedKey = doc.editSoundClip(
                session.key, grow: false,
                { ref in
                    ref.fadeOut = val < 1e-6 ? nil : val
                })
            {
                gestureSession?.key = updatedKey
            }

        case .trimIn, .trimOut:
            let leading = session.hit == .trimIn
            let anchor = leading ? baseClip.start : baseClip.end
            let raw = anchor + dt
            let s = bypassSnap ? raw : doc.snapTime(raw, tolerance: tol, exclude: [anchor])
            session.readout =
                leading ? "In \(TransportBar.timecode(max(0, s)))" : "Out \(TransportBar.timecode(max(0, s)))"
            gestureSession = session
            if let updatedKey = doc.editSoundClip(
                session.key, grow: false,
                { ref in
                    ref.trimEdge(of: baseClip, leading: leading, to: s, fps: doc.fps)
                })
            {
                gestureSession?.key = updatedKey
            }

        case .none:
            break
        }
    }

    private func handleDragEnded() {
        let moved = press.dragging
        _ = press.end()
        if passage != nil {
            PassageDrag.commit(doc)
            passage = nil
            return
        }
        if let event = eventPress {
            eventPress = nil
            if let draft = event.draft {
                doc.inspectStudioClip(event.placement, reveal: false)
                doc.editEvent(.update(draft), in: event.placement)
            } else {
                doc.openPerformance(event.placement, event: event.hit.event.id)
            }
            return
        }
        if let selection = stack, let row = layout.row(for: selection.role) {
            let clips = row.placements.filter { $0.containsPlayhead(selection.time) }
            if clips.count == 1, let clip = clips.first {
                doc.inspectStudioClip(clip)
                stack = nil
            } else if !clips.isEmpty {
                showStack = true
            }
            return
        }
        if scrubbing {
            doc.publishTime()
            scrubbing = false
            return
        }
        if let session = gestureSession {
            doc.endGesture()
            if moved, let readout = session.readout {
                doc.flash(readout)
            }
            gestureSession = nil
        }
    }

    private func cancelGestureIfNeeded() {
        if gestureSession != nil {
            doc.endGesture()
            gestureSession = nil
        }
        if passage != nil { doc.timelineUI.passageDraft = nil }
        passage = nil
        stack = nil
        showStack = false
        eventPress = nil
        _ = press.end()
        scrubbing = false
    }
}

private struct SoundStudioClipContextMenu: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    let time: Double
    let notes: NotePresenter?
    let dismiss: () -> Void
    @State private var submenu: Submenu = .root

    private enum Submenu { case root, role, chat }

    var body: some View {
        switch submenu {
        case .root:
            PopoverMenuSection(placement.displayName + " · " + placement.role.title)
            if placement.isRoleInferred {
                PopoverMenuSection("Role unassigned (inferred \(placement.role.title))")
            }
            if let status = placement.statusText {
                PopoverMenuSection(status)
            }
            if let part = placement.performance {
                PopoverMenuRow(title: "Edit \(part.countLabel)", symbol: "pianokeys") {
                    dismiss()
                    doc.openPerformance(placement, event: part.nearest(to: time)?.id)
                }
            } else {
                if !placement.separatedClips.isEmpty {
                    PopoverMenuRow(title: "Separate \(placement.separatedClips.count) sounds", symbol: "scissors") {
                        dismiss()
                        doc.splitRecording(placement)
                    }
                }
                if placement.canSplit(at: time) {
                    PopoverMenuRow(title: "Split here", symbol: "scissors") {
                        dismiss()
                        doc.splitRecording(placement, at: time)
                    }
                }
            }
            TimelineMomentAction(doc: doc, target: .clip(placement.key), dismiss: dismiss)
            PopoverMenuRow(title: "Chat actions", symbol: "message", hasSubmenu: true) {
                submenu = .chat
            }
            if Pref.chatEnabled, let selId = placement.key.selectionId {
                PopoverMenuRow(title: "Add note…", symbol: "bubble.left") {
                    dismiss()
                    notes?.begin(doc.chat, doc.soundNoteReferences(selId, at: time))
                }
            }
            PopoverMenuDivider()
            PopoverMenuRow(
                title: placement.isMutedByClip ? "Unmute clip" : "Mute clip",
                symbol: placement.isMutedByClip ? "speaker.wave.2" : "speaker.slash"
            ) {
                dismiss()
                doc.editSoundClip(placement.key, grow: false) { $0.mute = $0.mute == true ? nil : true }
            }
            PopoverMenuRow(
                title: "Change role", symbol: "tag", trailing: placement.role.title, hasSubmenu: true
            ) {
                submenu = .role
            }
            PopoverMenuRow(
                title: doc.soundStudio.showsAutomation ? "Hide automation curves" : "Show automation curves",
                symbol: "point.topleft.down.to.point.bottomright.curvepath"
            ) {
                dismiss()
                doc.soundStudio.showsAutomation.toggle()
            }
            if !placement.isReference, let id = placement.ref.id {
                PopoverMenuRow(title: "Duplicate at Playhead", symbol: "plus.square.on.square") {
                    dismiss()
                    doc.duplicateSound(id)
                }
            }
            PopoverMenuRow(title: "Move to Playhead", symbol: "arrow.right.to.line") {
                dismiss()
                doc.editSoundClip(placement.key, grow: true) { $0.offset = doc.time }
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Remove", symbol: "trash", destructive: true) {
                dismiss()
                if placement.isReference {
                    doc.removeAudio()
                } else if let id = placement.ref.id {
                    doc.apply([["op": "sound", "id": .string(id), "remove": true]])
                }
            }

        case .role:
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { submenu = .root }
            PopoverMenuSection("Assign stem role")
            ForEach(SoundStemRole.ordered) { role in
                PopoverMenuRow(
                    title: role.title,
                    symbol: SoundStemStyle.symbol(for: role),
                    checked: role == placement.role && !placement.isRoleInferred
                ) {
                    dismiss()
                    doc.assignSoundRole(placement.key, role: role)
                }
            }

        case .chat:
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { submenu = .root }
            SoundAIActionMenu(
                doc: doc,
                target: doc.makeSoundTimelineTarget(at: time, stem: placement.role, clip: placement.key),
                dismiss: dismiss)
        }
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
            TimelineMomentAction(doc: doc, target: .clip(.sound(id: id)), dismiss: dismiss)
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
