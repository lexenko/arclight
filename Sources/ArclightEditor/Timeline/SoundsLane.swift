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
                    .frame(height: row.height)
                if row.role != SoundStemRole.ordered.last {
                    Hairline()
                }
            }
        }
        .background(UI.raised.opacity(0.45))
    }
}

struct SoundStemHeaderRow: View {
    let doc: EditorDocument
    let row: SoundStemRow
    @State private var showGainPopover = false
    @State private var showOverflow = false
    @State private var draftDB: Double?

    private var overviewDescription: String {
        var text = "\(row.placements.count) clips · normalized layer peaks"
        if let p = row.selection(doc.soundClipKey(forSelection: doc.selectedSound)) {
            text +=
                " · \(p.displayName), \(TransportBar.timecode(p.clip.audibleStart))–\(TransportBar.timecode(p.clip.audibleEnd))"
            if let status = p.statusText { text += " · " + status }
        }
        return text
    }

    var body: some View {
        let role = row.role
        let mix = doc.stemMix(role)
        let tint = SoundStemStyle.tint(for: role)
        let soloed = doc.soundStudio.soloStem == role
        let dimmed = doc.soundStudio.soloStem != nil && !soloed
        let gainValue = draftDB.map { SoundStemStyle.linear(fromDB: $0) } ?? mix.effectiveGain

        HStack(spacing: 5) {
            Rectangle()
                .fill(tint.opacity(mix.isMuted || dimmed ? 0.3 : 0.95))
                .frame(width: 3)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: SoundStemStyle.symbol(for: role))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(mix.isMuted || dimmed ? UI.faint : tint)
                        .frame(width: 13)
                    Text(role.title)
                        .font(UI.small.weight(.semibold))
                        .foregroundStyle(mix.isMuted || dimmed ? UI.dim : UI.text)
                        .lineLimit(1)
                    if row.hasOverlap || row.expanded {
                        Button {
                            if doc.soundStudio.expandedStems.contains(role) {
                                doc.soundStudio.expandedStems.remove(role)
                            } else {
                                doc.soundStudio.slotPageByRole[role] = row.expandedPage(
                                    for: doc.soundClipKey(forSelection: doc.selectedSound))
                                doc.soundStudio.expandedStems.insert(role)
                            }
                        } label: {
                            Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(UI.dim)
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityLabel(row.expanded ? "Collapse \(role.title)" : "Expand \(role.title) layers")
                        .accessibilityValue(overviewDescription)
                        .help(row.expanded ? "Collapse layers" : "Open individual clips · " + overviewDescription)
                    }
                }
                HStack(spacing: 4) {
                    Text(
                        row.placements.isEmpty
                            ? "Empty"
                            : row.showsOverview
                                ? "\(row.placements.count) layers"
                                : row.expanded && row.pageCount > 1
                                    ? "Page \(row.page + 1)/\(row.pageCount)"
                                    : "\(row.placements.count) clip\(row.placements.count == 1 ? "" : "s")"
                    )
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(row.showsOverview ? UI.dim : UI.faint)
                    .lineLimit(1)
                    if row.placements.count > 1 {
                        Button {
                            showOverflow.toggle()
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(tint)
                                .padding(.horizontal, 4).frame(height: 14)
                                .background(RoundedRectangle(cornerRadius: 3).fill(UI.field))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(UI.border, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityLabel("Browse all clips in \(role.title)")
                        .help("Browse all clips in \(role.title)")
                        .fastPopover(isPresented: $showOverflow, edge: .trailing, align: .leading) {
                            TimelinePanel {
                                SoundStemOverflowPicker(doc: doc, row: row) { showOverflow = false }
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 2)

            // Stem Mute button
            Button {
                doc.toggleStemMute(role)
            } label: {
                Text("M")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(mix.isMuted ? UI.onAccent : UI.dim)
                    .frame(width: 20, height: 19)
                    .background(RoundedRectangle(cornerRadius: 4).fill(mix.isMuted ? UI.warning : UI.field))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(mix.isMuted ? .clear : UI.border, lineWidth: 1))
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help(
                mix.isMuted
                    ? "Unmute \(role.title) stem (preserves individual clip mutes)"
                    : "Mute \(role.title) stem in playback and export (preserves individual clip mutes)"
            )
            .accessibilityLabel("\(role.title) mute")
            .accessibilityValue(mix.isMuted ? "Muted" : "Audible")

            // Exclusive Stem Solo button
            Button {
                doc.toggleStemSolo(role)
            } label: {
                Text("S")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(soloed ? UI.onAccent : UI.dim)
                    .frame(width: 20, height: 19)
                    .background(RoundedRectangle(cornerRadius: 4).fill(soloed ? tint : UI.field))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(soloed ? .clear : UI.border, lineWidth: 1))
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help(
                soloed
                    ? "Exit \(role.title) solo (monitor only; export unchanged)"
                    : "Solo \(role.title) stem in monitor (export unchanged)"
            )
            .accessibilityLabel("\(role.title) solo")
            .accessibilityValue(soloed ? "Soloed" : "Off")

            // Gain chip opening quick slider bound to the same stem mix as SoundMixConsole
            Button {
                draftDB = SoundStemStyle.dB(fromLinear: mix.effectiveGain)
                showGainPopover.toggle()
            } label: {
                Text(SoundStemStyle.shortDB(gainValue))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(abs(gainValue - 1) > 0.01 ? UI.text : UI.dim)
                    .frame(width: 42, height: 19)
                    .background(RoundedRectangle(cornerRadius: 4).fill(UI.field))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.border, lineWidth: 1))
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help("\(role.title) stem gain · click to adjust (double-click fader to reset to 0 dB)")
            .fastPopover(isPresented: $showGainPopover, edge: .trailing, align: .leading) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("\(role.title) stem", systemImage: SoundStemStyle.symbol(for: role))
                            .font(UI.small.weight(.semibold)).foregroundStyle(tint)
                        Spacer()
                        Text(AudioClip.dB(gainValue)).font(UI.monoSmall).foregroundStyle(UI.text)
                    }
                    Slider(
                        value: Binding(
                            get: { draftDB ?? SoundStemStyle.dB(fromLinear: mix.effectiveGain) },
                            set: { v in
                                let snapped = abs(v) < 0.6 ? 0 : v
                                draftDB = snapped
                            }
                        ),
                        in: -60...12,
                        onEditingChanged: { editing in
                            if editing {
                                doc.beginGesture()
                            } else {
                                if let db = draftDB {
                                    doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                                }
                                doc.endGesture()
                                draftDB = nil
                            }
                        }
                    )
                    .accessibilityLabel("\(role.title) stem gain")
                    HStack {
                        Button("0 dB") {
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
                .popoverChrome(width: 220)
            }
        }
        .padding(.leading, 4).padding(.trailing, 6)
        .background(doc.soundStudio.focusedStem == role ? UI.selected.opacity(0.45) : .clear)
        .contentShape(Rectangle())
        .onTapGesture {
            doc.soundStudio.focusedStem = role
        }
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
    let doc: EditorDocument
    let layout: SoundStemLayout
    let width: CGFloat
    @Environment(\.notePresenter) private var notes

    @State private var gestureSession: SoundLaneGesture?
    @State private var press = PressTracker()
    @State private var scrubbing = false
    @State private var rangeAnchor: Double?
    @State private var rangeDraft: ClosedRange<Double>?
    @State private var hoverKey: SoundClipKey?
    @State private var hoverHit: SoundClipHit = .none
    @State private var overviewCache = SoundStemOverview.Cache()

    private var selectedKey: SoundClipKey? {
        doc.soundClipKey(forSelection: doc.selectedSound)
    }

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let totalH = max(layout.totalHeight, TL.stemRowH * 4)
        let showAutomation = doc.soundStudio.showsAutomation
        let selectedKey = self.selectedKey
        let solo = doc.soundStudio.soloStem
        let summaries = layout.rows.filter(\.showsOverview).map { row in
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
                    let action = "Add " + row.role.title.lowercased()
                    let hint = room > 265 ? action + " · Shift-drag to mark AI range" : action
                    ctx.draw(
                        Text(hint)
                            .font(.system(size: 10)).foregroundColor(UI.faint.opacity(0.75)),
                        at: CGPoint(x: 12, y: rowRect.midY), anchor: .leading)
                }
            }

            // AI Range band (committed or draft).
            if let bandRange = rangeDraft ?? doc.soundStudio.range?.closedRange {
                let a = map.x(bandRange.lowerBound)
                let b = map.x(bandRange.upperBound)
                let rect = CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)
                ctx.fill(Path(rect), with: .color(UI.ai.opacity(0.11)))
                for x in [a, b] {
                    ctx.fill(
                        Path(TimelineInk.lineRect(x, width: 1.5, height: size.height)),
                        with: .color(UI.ai.opacity(0.75)))
                }
            }

            for (row, columns) in summaries {
                SoundStemOverview.draw(
                    ctx, row: row, columns: columns, map: map,
                    selected: selectedKey, dimmed: solo != nil && solo != row.role)
            }

            // Draw clips per role; draw selected clip last so it always sits foremost.
            for row in layout.rows {
                let visible = row.visiblePlacements.sorted { a, b in
                    let aSel = a.key == selectedKey || a.key == gestureSession?.key
                    let bSel = b.key == selectedKey || b.key == gestureSession?.key
                    if aSel != bSel { return !aSel }
                    return a.clip.start < b.clip.start
                }
                for p in visible {
                    let box = SoundClipGeometry.box(for: p, in: row, map: map)
                    guard box.maxX > -4, box.minX < width + 4 else { continue }
                    let isSelected = p.key == selectedKey || p.key == gestureSession?.key
                    let isHovered = p.key == hoverKey
                    let activeHit = gestureSession?.key == p.key ? gestureSession?.hit : nil
                    let readout = gestureSession?.key == p.key ? gestureSession?.readout : nil
                    SoundEnvelopeDrawing.drawStemClip(
                        ctx, placement: p, box: box, map: map, viewWidth: width,
                        selected: isSelected, hovered: isHovered, activeHit: activeHit,
                        showAutomation: showAutomation, liveReadout: readout)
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
        }
        .frame(width: width, height: totalH)
        .onChange(of: selectedKey) { _, key in
            for row in layout.rows where row.expanded && row.selection(key) != nil {
                doc.soundStudio.slotPageByRole[row.role] = row.expandedPage(for: key)
            }
        }
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: map))
        .clipped()
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard gestureSession == nil else { return }
            if case .active(let pt) = phase, let hitInfo = resolveHit(at: pt, map: map) {
                hoverKey = hitInfo.placement.key
                hoverHit = hitInfo.hit
            } else {
                hoverKey = nil
                hoverHit = .none
            }
        }
        .cursor(currentCursor)
        .timelineContext(at: { point -> (placement: SoundClipPlacement?, role: SoundStemRole, time: Double)? in
            let row = layout.row(atY: point.y)
            let role = row?.role ?? .sfx
            let t = map.t(point.x)
            if let hit = resolveHit(at: point, map: map) {
                return (hit.placement, hit.placement.role, t)
            }
            return (nil, role, t)
        }) { ctxTarget, dismiss in
            if let p = ctxTarget.placement {
                SoundStudioClipContextMenu(
                    doc: doc, placement: p, time: ctxTarget.time, notes: notes, dismiss: dismiss)
            } else {
                let target = doc.makeSoundTimelineTarget(at: ctxTarget.time, stem: ctxTarget.role)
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

    private func resolveHit(
        at point: CGPoint, map: TimeMap
    ) -> (placement: SoundClipPlacement, box: CGRect, hit: SoundClipHit)? {
        guard let row = layout.row(atY: point.y) else { return nil }
        // Check selected clip first so overlapping clips prefer the foreground selection.
        let ordered = row.visiblePlacements.sorted { a, b in
            let aSel = a.key == selectedKey
            let bSel = b.key == selectedKey
            if aSel != bSel { return aSel }
            return a.clip.start > b.clip.start
        }
        for p in ordered {
            let box = SoundClipGeometry.box(for: p, in: row, map: map)
            let showHandles = p.key == selectedKey || p.key == hoverKey
            let hit = SoundClipGeometry.hitTest(point, placement: p, box: box, map: map, showHandles: showHandles)
            if hit != .none { return (p, box, hit) }
        }
        return nil
    }

    private func handleDragChanged(_ g: DragGesture.Value, map: TimeMap) {
        let tol = map.snapTolerance
        if gestureSession == nil && !scrubbing && rangeAnchor == nil {
            press.begin()
            if let row = layout.row(atY: g.startLocation.y) {
                doc.soundStudio.focusedStem = row.role
            }
            if NSEvent.modifierFlags.contains(.shift), resolveHit(at: g.startLocation, map: map) == nil {
                let t0 = max(0, min(doc.scene.duration, doc.snapTime(map.t(g.startLocation.x), tolerance: tol)))
                rangeAnchor = t0
                rangeDraft = t0...t0
                return
            }
            if let hitInfo = resolveHit(at: g.startLocation, map: map) {
                doc.selectSoundClip(hitInfo.placement.key)
                doc.soundStudio.focusedStem = hitInfo.placement.role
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

        if let anchor = rangeAnchor {
            let t = max(0, min(doc.scene.duration, doc.snapTime(map.t(g.location.x), tolerance: tol)))
            rangeDraft = min(anchor, t)...max(anchor, t)
            return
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
        if let draft = rangeDraft {
            if moved && draft.upperBound - draft.lowerBound >= 1 / max(doc.fps, 1) {
                doc.setSoundRange(from: draft.lowerBound, to: draft.upperBound)
            } else {
                doc.clearSoundRange()
            }
            rangeAnchor = nil
            rangeDraft = nil
            return
        }
        if scrubbing {
            doc.publishTime()
            scrubbing = false
            return
        }
        if let session = gestureSession {
            doc.endGesture()
            if !moved {
                doc.selectSoundClip(session.key)
            } else if let readout = session.readout {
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
        rangeAnchor = nil
        rangeDraft = nil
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

    private enum Submenu { case root, role, ai }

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
            PopoverMenuRow(title: "Direct with AI", symbol: "sparkles", hasSubmenu: true) {
                submenu = .ai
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

        case .ai:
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
