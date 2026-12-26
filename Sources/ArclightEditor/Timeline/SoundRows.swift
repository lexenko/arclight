import ArclightCore
import SwiftUI

enum SoundStemStyle {
    static func symbol(for role: SoundStemRole) -> String {
        switch role {
        case .music: return "music.note"
        case .ambience: return "wind"
        case .sfx: return "sparkles"
        case .voice: return "waveform.circle"
        }
    }

    static func tint(for role: SoundStemRole) -> Color {
        UI.stemTint(role)
    }

    /// Maps linear gain `0…4` (`-∞` to `+12 dB`) onto a tactile `0…1` vertical scale with unity (`0 dB` = `1.0`) at 0.72.
    static func normalizedGain(_ linear: Double) -> Double {
        let clamped = max(0, min(4, linear.isFinite ? linear : 1))
        guard clamped > 0.001 else { return 0 }
        let db = 20 * log10(clamped)
        // Map -60 dB…+12 dB linearly to 0…1 (0 dB lands at 60/72 = 0.8333, -60 dB at 0).
        return max(0, min(1, (db + 60.0) / 72.0))
    }

    static func linearGain(fromNormalized y: Double) -> Double {
        let clamped = max(0, min(1, y.isFinite ? y : 0))
        if clamped <= 0.005 { return 0 }
        let db = clamped * 72.0 - 60.0
        return min(4, max(0, pow(10.0, db / 20.0)))
    }

    static func dB(fromLinear g: Double) -> Double {
        guard g > 0.001 else { return -60 }
        return max(-60, min(12, 20 * log10(g)))
    }

    static func linear(fromDB db: Double) -> Double {
        if db <= -59.5 { return 0 }
        return min(4, max(0, pow(10.0, min(12, db) / 20.0)))
    }

    static func shortDB(_ gain: Double) -> String {
        guard gain > 0.001 else { return "−∞" }
        let db = 20 * log10(gain)
        if abs(db) < 0.05 { return "0 dB" }
        return String(format: "%@%.0f dB", db > 0 ? "+" : "−", abs(db))
    }
}

struct SoundClipPlacement: Identifiable, Equatable {
    let key: SoundClipKey
    let ref: AudioRef
    let clip: AudioClip
    let peaks: [Float]?
    let role: SoundStemRole
    let isReference: Bool
    let isRoleInferred: Bool
    let isMissingMedia: Bool
    let isMutedByClip: Bool
    let isMutedByStem: Bool
    let isIntensityExcluded: Bool
    var slot: Int

    var id: SoundClipKey { key }
    var displayName: String {
        if isReference { return (ref.src as NSString).lastPathComponent }
        return ref.id ?? (ref.src as NSString).lastPathComponent
    }
    // A printed part can have a long silent lead-in. Keep its actual edit boundaries intact.
    var firstScheduledCue: Double? {
        guard !clip.isLooped, ref.reverse != true else { return nil }
        // Cues on older, unavailable instruments are still useful for seeking.
        if let phrase = ref.phrase {
            let unit = (phrase.bpm.map { 60 / $0 } ?? 1) / (ClipFX(ref)?.rate ?? 1)
            guard unit.isFinite, unit > 0 else { return nil }
            let cues = phrase.notes.compactMap(\.first).map { clip.offset + $0 * unit - clip.trim }
                .filter { $0 >= clip.audibleStart && $0 < clip.audibleEnd }
            if let fx = ClipFX(ref), !fx.automation.isEmpty,
                let cue = cues.filter({ fx.automationGain(at: clip.filePosition(at: $0)) > 0.0001 }).min()
            {
                return cue
            }
            return cues.min()
        }
        return soundRegions.first(where: { $0.lowerBound >= clip.audibleStart && $0.lowerBound < clip.audibleEnd })?
            .lowerBound
    }

    var isAudiblySuppressed: Bool { isMutedByClip || isMutedByStem || isIntensityExcluded }
    var statusText: String? {
        if isMissingMedia { return "Missing media" }
        if isMutedByClip { return "Muted" }
        if isMutedByStem { return "\(role.title) muted" }
        if isIntensityExcluded { return "Excluded at this intensity" }
        return nil
    }
}

struct SoundStemRow: Identifiable {
    let role: SoundStemRole
    let placements: [SoundClipPlacement]
    let expanded: Bool
    let yOffset: CGFloat
    let height: CGFloat

    var id: SoundStemRole { role }

    var showsOverview: Bool { !placements.isEmpty && !expanded }
    var visiblePlacements: [SoundClipPlacement] { expanded ? placements : [] }
    var headerEnd: CGFloat { yOffset + TL.stemRowH }

    func lane(atY y: CGFloat) -> SoundClipPlacement? {
        guard expanded, y >= headerEnd, y < yOffset + height else { return nil }
        let i = Int((y - headerEnd) / TL.stemLaneH)
        return placements.indices.contains(i) ? placements[i] : nil
    }

    func selection(_ key: SoundClipKey?) -> SoundClipPlacement? {
        guard let key else { return nil }
        return placements.first { $0.key == key }
    }

}

struct SoundStemLayout {
    let rows: [SoundStemRow]
    let totalHeight: CGFloat
    let speech: [ClosedRange<Double>]

    func row(for role: SoundStemRole) -> SoundStemRow? {
        rows.first { $0.role == role }
    }

    func row(atY y: CGFloat) -> SoundStemRow? {
        rows.first { y >= $0.yOffset && y < $0.yOffset + $0.height }
    }

    func placement(for key: SoundClipKey) -> SoundClipPlacement? {
        for row in rows {
            if let found = row.placements.first(where: { $0.key == key }) { return found }
        }
        return nil
    }
}

extension EditorDocument {
    /// Keep occupied tracks together in Sound, preserving role order within each section.
    /// One named lane per source, in scene order. A move, trim or late-arriving waveform
    /// must never change the track under the pointer.
    func soundStemLayout(includeReference: Bool = true, onLoad: @escaping () -> Void = {}) -> SoundStemLayout {
        // Build raw clip list with stable session keys.
        var rawItems: [(key: SoundClipKey, ref: AudioRef, isRef: Bool, role: SoundStemRole)] = []
        if includeReference, let refAudio = scene.audio {
            let role = SoundStemRole.resolve(refAudio.role, isReference: true)
            rawItems.append((.reference, refAudio, true, role))
        }
        let sounds = scene.sounds ?? []
        var idCounts: [String: Int] = [:]
        for r in sounds {
            if let id = r.id, !id.isEmpty { idCounts[id, default: 0] += 1 }
        }
        for (idx, r) in sounds.enumerated() {
            let key: SoundClipKey
            if let id = r.id, !id.isEmpty, idCounts[id] == 1 {
                key = .sound(id: id)
            } else {
                key = .legacy(index: idx, src: r.src)
            }
            let role = SoundStemRole.resolve(r.role, isReference: false)
            rawItems.append((key, r, false, role))
        }

        let speech = cachedSpeechWindows()
        var rows: [SoundStemRow] = []
        var cursorY: CGFloat = 0
        let roles = SoundStemRole.ordered
        let occupied = Set(rawItems.map(\.role))
        // Keep the import targets in a completely empty scene.
        let hideEmpty = soundStudio.active && !soundStudio.showEmptyStems && !occupied.isEmpty
        let visibleOrder = roles.filter { !hideEmpty || occupied.contains($0) }
        for role in visibleOrder {
            let roleItems = rawItems.filter { $0.role == role }
            let stemMuted = scene.stemMix(for: role)?.isMuted == true
            let placements = roleItems.enumerated().map { slot, item -> SoundClipPlacement in
                let url = SceneAudio.url(item.ref, assets: assets)
                let entry = AudioFileCache.shared.entry(url, onLoad: onLoad)
                if entry?.peaks == nil { _ = StemPeakUpdates.shared.generation }
                let duration = entry?.info.duration ?? (max(0.25, item.ref.length ?? 1) + (item.ref.trim ?? 0))
                let clip = AudioClip(
                    item.ref, fileDuration: duration, sceneDuration: scene.duration,
                    speech: item.isRef || entry == nil ? [] : speech)
                return SoundClipPlacement(
                    key: item.key,
                    ref: item.ref,
                    clip: clip,
                    peaks: entry?.peaks,
                    role: role,
                    isReference: item.isRef,
                    isRoleInferred: !SoundStemRole.isKnown(item.ref.role),
                    isMissingMedia: entry == nil,
                    isMutedByClip: item.ref.mute == true,
                    isMutedByStem: stemMuted,
                    isIntensityExcluded: !item.isRef && !scene.includesSound(item.ref),
                    slot: slot
                )
            }

            let expanded = soundStudio.expandedStems.contains(role) && !placements.isEmpty
            let rowHeight = TL.stemRowH + (expanded ? TL.stemLaneH * CGFloat(placements.count) : 0)
            rows.append(
                SoundStemRow(
                    role: role, placements: placements, expanded: expanded, yOffset: cursorY, height: rowHeight))
            cursorY += rowHeight
        }

        return SoundStemLayout(rows: rows, totalHeight: cursorY, speech: speech)
    }

    private func cachedSpeechWindows() -> [ClosedRange<Double>] {
        guard let a = scene.audio, a.role == nil || a.role == "voice", a.mute != true, !a.src.isEmpty,
            !scene.isStemMuted(for: a, isReference: true)
        else { return [] }
        let url = SceneAudio.url(a, assets: assets)
        let key = "\(scene.id)|\(url.path)|\(FileStamp.of(url.path))|\(a.offset ?? 0)|\(a.trim ?? 0)|\(scene.duration)"
        if let cached = laneMemo.speech[key] { return cached }
        // Only pull already-analyzed or small audio synchronously; heavy files warm in background.
        if (AudioFileCache.shared.entry(url, onLoad: {})?.info.duration ?? 999) <= 20 {
            let phrases = SoundAudit.speechPhrases(scene, assets: assets)
            laneMemo.speech[key] = phrases
            return phrases
        }
        SceneAudio.warm(scene, assets: assets)
        return []
    }
}

struct SoundStemOverflowPicker: View {
    let doc: EditorDocument
    let row: SoundStemRow
    var at: Double?
    let dismiss: () -> Void

    var body: some View {
        let clips = row.placements.filter { p in at.map(p.containsPlayhead) ?? true }.sorted {
            ($0.firstScheduledCue ?? $0.clip.start, $0.slot) < ($1.firstScheduledCue ?? $1.clip.start, $1.slot)
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: SoundStemStyle.symbol(for: row.role))
                    .foregroundStyle(SoundStemStyle.tint(for: row.role))
                Text(row.role.title).font(UI.small.weight(.semibold))
                Spacer()
                Text(
                    at.map { "At \(TransportBar.timecode($0))" }
                        ?? "\(clips.count) \(clips.count == 1 ? "clip" : "clips")"
                )
                .font(UI.monoSmall).foregroundStyle(UI.dim)
            }
            .foregroundStyle(UI.text).padding(.horizontal, 12).frame(height: 36)
            Hairline()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(clips) { p in
                            SoundStackItem(doc: doc, placement: p, dismiss: dismiss).id(p.key)
                        }
                    }
                }
                .frame(height: CGFloat(min(8, clips.count)) * 44)
                .onAppear {
                    if let key = doc.soundClipKey(forSelection: doc.selectedSound) { proxy.scrollTo(key) }
                }
            }
        }
        .padding(5)
        .frame(width: 304)
    }
}

private struct SoundStackItem: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    let dismiss: () -> Void
    @State private var hover = false

    var body: some View {
        let p = placement
        let selected = p.key.selectionId != nil && p.key.selectionId == doc.selectedSound
        let title = p.displayName
        let start = TransportBar.timecode(p.clip.audibleStart)
        let end = TransportBar.timecode(p.clip.audibleEnd)
        let status = p.monitorIssue(in: doc).map { " · " + $0 } ?? ""
        HStack(spacing: 4) {
            Button {
                dismiss()
                doc.inspectStudioClip(p)
            } label: {
                HStack(spacing: 9) {
                    Image(
                        systemName: selected ? "checkmark" : p.isMissingMedia ? "exclamationmark.triangle" : "waveform"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(p.isMissingMedia ? UI.warning : SoundStemStyle.tint(for: p.role)).frame(width: 14)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(UI.small.weight(.medium)).foregroundStyle(UI.text).truncationMode(.middle)
                        Text(start + " – " + end + status).font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(p.isMissingMedia ? UI.warning : UI.dim)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }.frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help("Select \(title) at the current playhead")
            .accessibilityAddTraits(selected ? .isSelected : [])
            IconButton(symbol: "arrow.right.to.line", help: "Jump to the start of \(title)") {
                dismiss()
                doc.cueStudioClip(p)
            }
            .accessibilityLabel("Jump to the start of \(title)")
        }
        .padding(.horizontal, 8)
        .background(selected ? UI.selected : hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
        .onHover { hover = $0 }
    }
}

extension AudioRef {
    mutating func trimEdge(of clip: AudioClip, leading: Bool, to time: Double, fps: Double) {
        let minimum = min(1 / fps, max(0, clip.end - clip.start))
        if leading {
            let start = clip.trimmedStart(to: time, minLength: minimum)
            offset = start.offset
            trim = max(0, start.trim)
            if clip.length != nil { length = max(minimum, clip.end - start.offset) }
        } else {
            let target = max(minimum, time - clip.start)
            length = clip.isLooped ? target : min(clip.fileDuration - clip.trim, target)
            if let length, length <= 0 { self.length = nil }
        }
    }
}

struct SoundOverview: View {
    let doc: EditorDocument
    let width: CGFloat
    @State private var loads = 0
    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let _ = loads
        let items = doc.soundRows()
        Canvas { ctx, size in
            // A peak overview for navigation. Take the maximum at each pixel so a
            // long stack of overlapping clips never piles up into an opaque block.
            var bins = [CGFloat](repeating: 0, count: max(1, Int(size.width.rounded(.up))))
            for item in items
            where doc.scene.includesSound(item.ref) && item.ref.mute != true
                && !doc.scene.isStemMuted(for: item.ref, isReference: false)
            {
                let c = item.clip
                let stemG = doc.scene.effectiveStemGain(for: item.ref, isReference: false)
                let lo = max(0, Int(map.x(c.start).rounded(.down)))
                let hi = min(bins.count, Int(map.x(c.end).rounded(.up)))
                guard hi > lo, c.fileDuration > 0 else { continue }
                for i in lo..<hi {
                    let t = map.t(CGFloat(i))
                    guard let peaks = item.peaks, !peaks.isEmpty else { bins[i] = max(0.1, bins[i]); continue }
                    let peak = c.waveformPeak(peaks, from: t, to: map.t(CGFloat(i + 1)))
                    let amp = CGFloat(peak) * c.envelope(at: max(t, c.start)) * stemG
                    bins[i] = max(bins[i], min(1, amp))
                }
            }
            var wave = Path()
            for (i, v) in bins.enumerated() where v > 0 {
                let h = max(1, v.squareRoot() * size.height * 0.38)
                wave.move(to: CGPoint(x: CGFloat(i) + 0.5, y: size.height / 2 - h))
                wave.addLine(to: CGPoint(x: CGFloat(i) + 0.5, y: size.height / 2 + h))
            }
            ctx.stroke(wave, with: .color(UI.focus.opacity(0.78)), lineWidth: 1)
            let end = map.x(doc.scene.duration)
            TimelineInk.drawPastEnd(ctx, size, endX: end)
            TimelineInk.drawEndLine(ctx, size, endX: end)
        }.frame(width: width, height: TL.soundsRowH + (doc.motionSoundsCollapsed ? 4 : 0))
            .onReceive(NotificationCenter.default.publisher(for: AudioFileCache.loaded)) { _ in loads += 1 }
            .overlay(TimelineInk.Playhead(clock: doc.clock, map: map)).clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged {
                    doc.scrub(to: map.t($0.location.x), tolerance: map.snapTolerance)
                }.onEnded { _ in doc.publishTime() })
    }
}

struct SoundRowLabel: View {
    let doc: EditorDocument
    let clips: [AudioRef]
    private func select(_ ref: AudioRef) {
        doc.selection = nil; doc.multiSelection = []
        doc.selectedSound = ref.id
    }
    var body: some View {
        HStack(spacing: 4) {
            if let ref = clips.first, clips.count == 1, let id = ref.id {
                Button {
                    select(ref)
                } label: {
                    Text(id).font(UI.small).foregroundStyle(doc.selectedSound == id ? UI.text : UI.dim)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help(ref.src)
                IconButton(symbol: "headphones", help: "Solo this sound for playback", active: doc.soloSound == id) {
                    doc.toggleClipSolo(id)
                }
                IconButton(
                    symbol: ref.mute == true ? "speaker.slash" : "speaker.wave.1",
                    help: "Mute this sound in playback and export", active: ref.mute == true
                ) {
                    doc.apply([["op": "sound", "id": .string(id), "mute": ref.mute == true ? .null : true]])
                }
            } else if !clips.isEmpty {
                let active = clips.first { $0.id != nil && $0.id == doc.selectedSound }
                TimelineMenu(title: active?.id ?? "\(clips.count) clips", stretch: true) { dismiss in
                    PopoverMenuSection("\(clips.count) clips")
                    ForEach(clips.sorted { ($0.offset ?? 0) < ($1.offset ?? 0) }, id: \.id) { ref in
                        PopoverMenuRow(
                            title: ref.id ?? ref.src, trailing: TransportBar.timecode(max(0, ref.offset ?? 0)),
                            checked: ref.id != nil && ref.id == doc.selectedSound
                        ) {
                            dismiss()
                            select(ref)
                            doc.playing = false
                            doc.time = doc.clampedTime(max(0, ref.offset ?? 0))
                            doc.followPlayhead()
                        }
                    }
                }
            }
        }.padding(.leading, 24).padding(.trailing, 6).frame(height: TL.soundsRowH)
            .background(clips.contains { $0.id != nil && $0.id == doc.selectedSound } ? UI.selected : .clear)
    }
}
