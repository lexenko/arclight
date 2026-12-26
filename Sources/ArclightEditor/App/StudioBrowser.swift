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
        @Bindable var studio = doc.soundStudio
        VStack(spacing: 0) {
            AnimatedTabs(options: StudioBrowserTab.allCases, selection: $studio.browserTab, fill: true) { $0.rawValue }
                .padding(7)
            Hairline()
            TabPage(selection: studio.browserTab) {
                switch studio.browserTab {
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

    /// Clip solo bypasses mute and intensity, but keeps the clip and stem gains.
    func monitorIssue(in doc: EditorDocument) -> String? {
        if isMissingMedia { return "Missing media" }
        if let solo = doc.soloSound, solo != key.selectionId { return "Other clip soloed" }
        if let stem = doc.soundStudio.soloStem, stem != role { return "\(stem.title) soloed" }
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
            if all.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "waveform").font(.system(size: 25)).foregroundStyle(UI.dim)
                    Text("Add your first sound").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    Button("Browse library") { doc.soundStudio.browserTab = .library }
                        .buttonStyle(PillButtonStyle(primary: true))
                    Button("Import audio…") { doc.importSound() }.buttonStyle(PillButtonStyle(compact: true))
                }
                Spacer()
            } else {
                EditorSearchField(placeholder: "Search clips and stems", query: $query)
                    .onSubmit {
                        if let first = filtered(clips).first { endEditing(); doc.inspectStudioClip(first) }
                    }
                    .help("Search by name, file or stem. Press Return to select the first match.")
                    .padding(.horizontal, 10).padding(.top, 10)
                HStack(spacing: 5) {
                    filter("All", atPlayhead: false)
                    filter("At playhead", atPlayhead: true)
                    Spacer(minLength: 0)
                    Text(String(visible.count)).font(UI.monoSmall).foregroundStyle(UI.dim)
                        .padding(.trailing, 4).accessibilityLabel("\(visible.count) clips")
                }
                .tabIndicator(for: here)
                .padding(.horizontal, 8).padding(.vertical, 5)
                Hairline()
                monitorStatus.transition(.opacity)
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
                            .onChange(
                                of: [
                                    doc.moment.auditionClip ?? doc.selectedSound, monitorTitle == nil ? nil : "visible",
                                ], initial: true
                            ) {
                                if let key = doc.soundClipKey(
                                    forSelection: doc.moment.auditionClip ?? doc.selectedSound)
                                {
                                    reader.scrollTo(key)
                                }
                            }
                        }
                    }
                }
                Hairline()
                HStack(spacing: 4) {
                    Button {
                        doc.importSound()
                    } label: {
                        Label("Import…", systemImage: "plus")
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                    Spacer()
                    stepButton(-1, visible: visible)
                    stepButton(1, visible: visible)
                }.padding(.horizontal, 10).padding(.vertical, 7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.tabs, value: monitorTitle != nil)
        .background { StudioClipCursor(clock: doc.clock, clips: all, active: $underPlayhead) }
    }

    private func filter(_ title: String, atPlayhead: Bool) -> some View {
        let active = here == atPlayhead
        return Button {
            here = atPlayhead
        } label: {
            Text(title).font(UI.small.weight(.medium)).lineLimit(1)
                .tabPill(selected: active, padding: 7, height: 26, gap: 0, hitHeight: 26)
        }.buttonStyle(.plain).cursor(.pointingHand)
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(
                atPlayhead
                    ? "Clips at this time. While paused, quiet and muted clips follow those with signal."
                    : "Show all matching clips")
    }

    private var monitorTitle: String? {
        let solo =
            doc.soloSound.map { $0 == EditorDocument.sceneAudioId ? "Scene audio" : $0 }
            ?? doc.soundStudio.soloStem?.title
        if let solo { return "Solo · \(solo)" }
        if doc.monitorVolume == 0 { return "Monitor muted" }
        let compare = doc.soundStudio.comparison
        guard compare.active else { return nil }
        if compare.preparing { return "Preparing comparison…" }
        if compare.error != nil { return "Preview unavailable" }
        return "Monitor · \(doc.studioComparisonTitle)"
    }

    @ViewBuilder private var monitorStatus: some View {
        if let title = monitorTitle {
            let solo = doc.soloSound != nil || doc.soundStudio.soloStem != nil
            HStack(spacing: 6) {
                Label(title, systemImage: doc.monitorVolume == 0 && !solo ? "speaker.slash" : "headphones")
                    .lineLimit(1).truncationMode(.middle).help(title)
                if solo {
                    Spacer(minLength: 2)
                    IconButton(symbol: "xmark", help: "Clear solo") { doc.clearAnySolo() }.accessibilityLabel(
                        "Clear solo")
                }
            }
            .font(UI.small.weight(.medium)).foregroundStyle(UI.focus)
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(UI.focus.opacity(0.07))
        }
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
            Button {
                doc.inspectStudioClip(p)
            } label: {
                HStack(spacing: 7) {
                    Image(
                        systemName: p.isMissingMedia
                            ? "exclamationmark.triangle"
                            : issue == nil ? SoundStemStyle.symbol(for: p.role) : "speaker.slash"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.isMissingMedia ? UI.warning : issue == nil ? tint : UI.dim)
                    .frame(width: 18, height: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.displayName).font(UI.font.weight(selected ? .semibold : .medium))
                            .foregroundStyle(issue == nil || selected ? UI.text : UI.label2).truncationMode(.middle)
                        Group {
                            if let issue {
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
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if issue == nil, let peaks = p.peaks {
                        StudioClipWaveform(clip: p.clip, peaks: peaks, tint: atPlayhead && !quiet ? tint : UI.faint)
                            // Leave room for the title even with always-visible macOS scroll bars.
                            .containerRelativeFrame(.horizontal) { width, _ in min(40, max(20, width - 192)) }
                            .frame(height: 21)
                            .opacity(atPlayhead ? 0.88 : 0.65)
                            .help(atPlayhead ? "At playhead" : "Outside the playhead")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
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
            if let id {
                let solo = doc.soloSound == id
                Button {
                    doc.toggleClipSolo(id)
                } label: {
                    Image(systemName: "headphones").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(solo ? UI.onAccent : hover ? UI.text : UI.dim)
                        .frame(width: 27, height: 27).contentShape(Rectangle())
                        .background(solo ? UI.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help(solo ? "Clear solo" : "Solo during playback · export stays unchanged")
                    .accessibilityLabel("Solo \(p.displayName)")
                    .accessibilityValue(solo ? "On" : "Off")
                    .accessibilityAddTraits(solo ? .isSelected : [])
                    .disabled(p.isMissingMedia && !solo)
            } else {
                IconButton(symbol: "pencil", help: "Assign a unique clip ID and edit") {
                    if let key = doc.editSoundClip(p.key, { _ in }) { doc.selectSoundClip(key) }
                }.accessibilityLabel("Assign an ID and edit \(p.displayName)")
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
            Button("Select clip range") { doc.selectStudioRange(for: p.clip) }
                .disabled(doc.moment.pinnedPassage != nil || p.clip.audibleEnd <= p.clip.audibleStart)
            Divider()
            Button(p.isMutedByClip ? "Unmute clip" : "Mute clip") {
                doc.editSoundClip(p.key) { $0.mute = $0.mute == true ? nil : true }
            }
        }
    }
}
