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

    /// Maps linear gain `0…4` (`-∞` to `+12 dB`) onto a tactile `0…1` vertical scale with unity at 60/72.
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
                }.buttonStyle(.plain).cursor(.pointingHand).help(ref.src)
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
                ThemedMenu(title: active?.id ?? "\(clips.count) clips", stretch: true) { dismiss in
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
