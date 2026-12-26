import ArclightCore
import SwiftUI

enum StudioBrowserTab: String, CaseIterable {
    case clips = "Clips"
    case library = "Library"
    case project = "Project"
}

struct StudioBrowser: View {
    let doc: EditorDocument

    var body: some View {
        let studio = doc.soundStudio
        let tabs: [StudioBrowserTab] = doc.soundTrackCount == 0 ? [.library, .project] : StudioBrowserTab.allCases
        let selection = Binding(
            get: { tabs.contains(studio.browserTab) ? studio.browserTab : .library },
            set: { studio.browserTab = $0 })
        VStack(spacing: 0) {
            AnimatedTabs(options: tabs, selection: selection, fill: true) { $0.rawValue }
                .padding(7)
            Hairline()
            TabPage(selection: selection.wrappedValue) {
                switch selection.wrappedValue {
                case .clips: StudioClips(doc: doc)
                case .library: StudioLibrary(doc: doc)
                case .project: LeftSidebar(doc: doc)
                }
            }
        }
        .background(UI.panel)
    }
}

extension SoundClipPlacement {
    func containsPlayhead(_ seconds: Double) -> Bool {
        clip.audibleStart <= seconds && seconds < clip.audibleEnd
    }

    func matchesSearch(_ query: String) -> Bool {
        let text = [displayName, ref.src, role.title, role.rawValue, statusText ?? ""].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            text.localizedCaseInsensitiveContains(String($0))
        }
    }

    func soloIssue(in doc: EditorDocument) -> String? {
        if let solo = doc.soloSound, solo != key.selectionId { return "Other clip soloed" }
        if let stem = doc.soundStudio.soloStem, stem != role { return "\(stem.title) soloed" }
        return nil
    }

    /// Clip solo bypasses mute and intensity, but keeps the clip and stem gains.
    func monitorIssue(in doc: EditorDocument) -> String? {
        if isMissingMedia { return "Missing media" }
        if let solo = soloIssue(in: doc) { return solo }
        if doc.soloSound == nil, let statusText { return statusText }
        if clip.gain == 0 { return "Zero clip level" }
        if doc.stemMix(role).effectiveGain == 0 { return "Zero stem level" }
        return nil
    }

    /// Some stems span the whole scene with long stretches of digital silence.
    /// These normalized source peaks are a hint, not a measurement of mix loudness.
    func quietAtPlayhead(_ seconds: Double) -> Bool {
        guard containsPlayhead(seconds), let peaks, !peaks.isEmpty else { return false }
        return clip.waveformPeak(peaks, from: seconds - 0.025, to: seconds + 0.075) < 0.001
    }
}

extension EditorDocument {
    var studioComparisonTitle: String {
        let comparison = soundStudio.comparison
        guard moment.reviewing && comparison.candidateScene != nil else { return comparison.side.title }
        return comparison.side == .a ? "Before" : "Proposed"
    }

    func selectStudioRange(for clip: AudioClip) {
        let range = SoundTimelineRange.enclosing(clip, fps: fps, duration: scene.duration)
        setSoundRange(frames: range.startFrame, endExclusive: range.endFrameExclusive)
    }

    /// Clicking a row should never move the listening position. Legacy clips require
    /// an explicit edit to acquire an unambiguous ID.
    func inspectStudioClip(_ placement: SoundClipPlacement, reveal: Bool = true) {
        guard soundRef(placement.key) != nil else { return }
        if moment.reviewing { hideMoment() }
        soundStudio.focusedStem = placement.role
        if reveal { soundStudio.revealClip = placement.key }
        soundStudio.expandedStems.insert(placement.role)
        if placement.key.selectionId == nil {
            selectSoundClip(nil)
        } else {
            selectSoundClip(placement.key)
        }
    }

    func cueStudioClip(_ placement: SoundClipPlacement) {
        inspectStudioClip(placement)
        playing = false
        time = clampedTime(placement.firstScheduledCue ?? placement.clip.audibleStart)
        followPlayhead()
    }

    var studioShortcutInTextField: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return [event.window, NSApp.keyWindow].contains { ($0?.firstResponder as? NSTextView)?.isEditable == true }
    }
}

private struct StudioClips: View {
    let doc: EditorDocument
    @State private var query = ""
    @State private var here = false
    @State private var underPlayhead: Set<SoundClipKey> = []

    private var clips: [SoundClipPlacement] {
        doc.soundStemLayout().rows.flatMap(\.placements)
            .map { (time: $0.firstScheduledCue ?? $0.clip.start, clip: $0) }
            .sorted { ($0.time, $0.clip.key.stableSortKey) < ($1.time, $1.clip.key.stableSortKey) }
            .map(\.clip)
    }

    private func filtered(_ clips: [SoundClipPlacement]) -> [SoundClipPlacement] {
        let matching = query.isEmpty ? clips : clips.filter { $0.matchesSearch(query) }
        guard here else { return matching }
        let current = matching.filter { underPlayhead.contains($0.key) }
        guard !doc.playing else { return current }
        // Keep all overlaps reachable. Prioritize actual signal only while paused so rows
        // never move under the pointer with every attack during playback.
        let groups = Dictionary(grouping: current) { clip in
            if clip.monitorIssue(in: doc) != nil { return 2 }
            return clip.quietAtPlayhead(doc.time) ? 1 : 0
        }
        return [0, 1, 2].flatMap { groups[$0] ?? [] }
    }

    var body: some View {
        let all = clips
        let visible = filtered(all)
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                EditorSearchField(placeholder: here ? "At playhead" : "Search clips", query: $query)
                    .onSubmit {
                        if let first = filtered(clips).first { endEditing(); doc.inspectStudioClip(first) }
                    }
                    .help("Search by name, file or group. Press Return to select the first match.")
                IconButton(
                    symbol: here ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
                    help: here ? "Show all clips" : "Only show clips at the playhead", active: here
                ) { here.toggle() }
                .accessibilityLabel("Clips at playhead").accessibilityValue(here ? "On" : "Off")
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            Hairline()
            TabPage(selection: here) {
                if visible.isEmpty {
                    VStack(spacing: 8) {
                        Text(here && underPlayhead.isEmpty ? "No clips at this position" : "No matching clips")
                            .font(UI.small).foregroundStyle(UI.label2)
                        Button("Show all clips") {
                            query = ""; here = false
                        }
                        .buttonStyle(PillButtonStyle(compact: true))
                    }
                    .padding(.top, 22)
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(visible) { clip in
                                    StudioClipRow(
                                        doc: doc, placement: clip, atPlayhead: underPlayhead.contains(clip.key),
                                        quiet: here && !doc.playing && clip.quietAtPlayhead(doc.time)
                                    )
                                    .id(clip.key)
                                }
                            }.padding(5)
                        }
                        .onChange(of: doc.moment.auditionClip ?? doc.selectedSound, initial: true) {
                            if let key = doc.soundClipKey(
                                forSelection: doc.moment.auditionClip ?? doc.selectedSound)
                            {
                                reader.scrollTo(key)
                            }
                        }
                    }
                }
            }
            if let title = monitorTitle {
                Label(title, systemImage: doc.monitorVolume == 0 ? "speaker.slash" : "headphones")
                    .lineLimit(1).truncationMode(.middle).help(title)
                    .font(UI.small.weight(.medium)).foregroundStyle(UI.focus)
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                    .background(UI.focus.opacity(0.07)).transition(.opacity)
            }
            Hairline()
            HStack(spacing: 4) {
                // Solo must not move any clip, even the last visible row.
                if let solo {
                    Button {
                        doc.importSound()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .help("Import audio…").accessibilityLabel("Import audio")
                    Button("Clear solo") { doc.clearAnySolo() }
                        .buttonStyle(PillButtonStyle(compact: true)).fixedSize()
                        .help("Return from \(solo) to the full mix").accessibilityValue(solo)
                } else {
                    Button {
                        doc.importSound()
                    } label: {
                        Label("Import…", systemImage: "plus")
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                }
                Spacer(minLength: 0)
                if here || !query.isEmpty {
                    Text("\(visible.count)/\(all.count)").font(UI.monoSmall).foregroundStyle(UI.dim)
                        .accessibilityLabel("\(visible.count) of \(all.count) clips")
                }
                stepButton(-1, visible: visible)
                stepButton(1, visible: visible)
            }.padding(.horizontal, 10).padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.tabs, value: monitorTitle != nil)
        .background { StudioClipCursor(clock: doc.clock, clips: all, active: $underPlayhead) }
    }

    private var solo: String? {
        doc.soloSound.map { $0 == EditorDocument.sceneAudioId ? "Scene audio" : $0 }
            ?? doc.soundStudio.soloStem?.title
    }

    private var monitorTitle: String? {
        if doc.monitorVolume == 0 { return "Monitor muted" }
        let compare = doc.soundStudio.comparison
        guard compare.active else { return nil }
        if compare.preparing { return "Preparing comparison…" }
        if compare.error != nil { return "Preview unavailable" }
        guard compare.side == .a || compare.candidateScene != nil else { return nil }
        return "Monitor · \(doc.studioComparisonTitle)"
    }

    private func neighbor(_ step: Int, in visible: [SoundClipPlacement]) -> SoundClipPlacement? {
        let clips = visible.filter { $0.key.selectionId != nil }
        let index = clips.firstIndex { $0.key.selectionId == doc.selectedSound }
        let target = index.map { $0 + step } ?? (step > 0 ? 0 : clips.count - 1)
        return clips.indices.contains(target) ? clips[target] : nil
    }

    private func stepButton(_ step: Int, visible: [SoundClipPlacement]) -> some View {
        let forward = step > 0
        let title = forward ? "Next clip" : "Previous clip"
        return Button {
            // AppKit can retain an enabled key equivalent across selection and filter changes.
            guard !doc.studioShortcutInTextField, let next = neighbor(step, in: filtered(clips)) else { return }
            doc.inspectStudioClip(next)
        } label: {
            Image(systemName: forward ? "chevron.down" : "chevron.up")
                .font(.system(size: 11, weight: .semibold)).frame(width: 14)
        }
        .buttonStyle(PillButtonStyle(compact: true))
        .keyboardShortcut(forward ? "]" : "[", modifiers: .command)
        .disabled(neighbor(step, in: visible) == nil).accessibilityLabel(title)
        .help("\(title) in the list (\(forward ? "⌘]" : "⌘[")) · keep the playhead here")
    }
}

/// The play clock is observed only here. Rebuild the list at clip boundaries, not on every playback tick.
private struct StudioClipCursor: View {
    let clock: PlayClock
    let clips: [SoundClipPlacement]
    @Binding var active: Set<SoundClipKey>
    var body: some View {
        let t = clock.time
        let keys = Set(clips.compactMap { $0.containsPlayhead(t) ? $0.key : nil })
        Color.clear.allowsHitTesting(false)
            .onChange(of: keys, initial: true) { _, current in if active != current { active = current } }
    }
}

private struct StudioClipRow: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    let atPlayhead: Bool
    let quiet: Bool
    @State private var hover = false

    var body: some View {
        let p = placement
        let id = p.key.selectionId
        let selected = id != nil && (doc.moment.auditionClip ?? doc.selectedSound) == id
        let tint = SoundStemStyle.tint(for: p.role)
        let issue = p.monitorIssue(in: doc)
        let interval = "\(TransportBar.timecode(p.clip.audibleStart)) – \(TransportBar.timecode(p.clip.audibleEnd))"
        HStack(spacing: 4) {
            if let id {
                let solo = doc.soloSound == id
                Button {
                    doc.toggleClipSolo(id)
                } label: {
                    Image(
                        systemName: solo || hover && !p.isMissingMedia
                            ? "headphones"
                            : p.isMissingMedia
                                ? "exclamationmark.triangle"
                                : issue == nil ? SoundStemStyle.symbol(for: p.role) : "speaker.slash"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(solo ? UI.onAccent : p.isMissingMedia ? UI.warning : issue == nil ? tint : UI.dim)
                    .frame(width: 24, height: 26).contentShape(Rectangle())
                    .background(solo ? UI.accent : .clear, in: RoundedRectangle(cornerRadius: 5))
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help(solo ? "Clear solo" : "Solo \(p.displayName) during playback only")
                    .accessibilityLabel("Solo \(p.displayName)")
                    .accessibilityValue(solo ? "On" : "Off")
                    .accessibilityAddTraits(solo ? .isSelected : [])
                    .disabled(p.isMissingMedia && !solo)
            } else {
                IconButton(symbol: "pencil", help: "Assign a unique clip ID and edit") {
                    if let key = doc.editSoundClip(p.key, { _ in }) { doc.selectSoundClip(key) }
                }.accessibilityLabel("Assign an ID and edit \(p.displayName)")
            }
            Button {
                doc.inspectStudioClip(p)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.displayName).font(UI.font.weight(selected ? .semibold : .medium))
                        .foregroundStyle(issue == nil || selected ? UI.text : UI.label2).truncationMode(.middle)
                    Group {
                        if let issue, p.isMissingMedia || p.soloIssue(in: doc) == nil {
                            Text(issue)
                        } else if quiet {
                            Text("Quiet here")
                        } else {
                            if let cue = p.firstScheduledCue {
                                Text("\(p.role.title) · cue \(fmt(rounded(cue, places: 2)))s")
                            } else {
                                Text("\(p.role.title) at \(fmt(rounded(p.clip.audibleStart, places: 2)))s")
                            }
                        }
                    }
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(p.isMissingMedia && UI.isDark ? UI.warning : UI.dim)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help(
                "\(p.ref.src)\n\(p.role.title) · \(interval)\n\(issue.map { $0 + "\n" } ?? "")Select without moving the playhead. Right-click for more actions."
            )
            .accessibilityLabel(
                "\(p.displayName), \(p.role.title), \(interval)\(issue.map { ", " + $0 } ?? "")\(atPlayhead ? ", at playhead" : "")\(quiet ? ", quiet here" : "")"
            )
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let edit = SoundPartAction(p) {
                SoundPartButton(doc: doc, placement: p, action: edit)
                    .fixedSize()
            } else if issue == nil, let peaks = p.peaks {
                StudioClipWaveform(clip: p.clip, peaks: peaks, tint: atPlayhead && !quiet ? tint : UI.faint)
                    .frame(width: 42, height: 18)
                    .contentShape(Rectangle())
                    .onTapGesture { doc.inspectStudioClip(p) }
                    .cursor(.pointingHand)
            }
        }
        .padding(.horizontal, 6)
        .background(selected ? UI.selected : (hover ? UI.hover : .clear), in: RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) {
            if selected { Capsule().fill(tint).frame(width: 2, height: 24).allowsHitTesting(false) }
        }
        .onHover { hover = $0 }
        .contextMenu {
            if doc.canDirectMoment && id != nil {
                Button(doc.moment.needsAttention ? "Return to Moment…" : "Direct a Moment…") {
                    doc.openMoment(clip: p.key)
                }
                Divider()
            }
            Button(p.firstScheduledCue == nil ? "Go to clip start" : "Go to first cue") { doc.cueStudioClip(p) }
            if let id {
                Button(doc.soloSound == id ? "Clear solo" : "Solo clip") { doc.toggleClipSolo(id) }
                    .disabled(p.isMissingMedia && doc.soloSound != id)
            }
            Button("Select clip range") { doc.selectStudioRange(for: p.clip) }
                .disabled(doc.moment.pinnedPassage != nil || p.clip.audibleEnd <= p.clip.audibleStart)
            Divider()
            Button(p.isMutedByClip ? "Unmute clip" : "Mute clip") {
                doc.editSoundClip(p.key) { $0.mute = $0.mute == true ? nil : true }
            }
        }
    }
}
