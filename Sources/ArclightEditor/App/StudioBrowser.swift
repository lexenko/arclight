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
            switch studio.browserTab {
            case .clips: StudioClips(doc: doc)
            case .library: StudioLibrary(doc: doc)
            case .project: LeftSidebar(doc: doc)
            }
            if Pref.panelEnabled {
                Hairline()
                AILauncher(doc: doc).padding(9)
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
}

extension EditorDocument {
    /// Clicking a row should never move the listening position. Legacy clips require
    /// an explicit edit to acquire an unambiguous ID.
    func inspectStudioClip(_ placement: SoundClipPlacement) {
        guard soundRef(placement.key) != nil else { return }
        soundStudio.focusedStem = placement.role
        soundStudio.slotPageByRole[placement.role] = placement.slot / 2
        if placement.key.selectionId == nil {
            soundStudio.expandedStems.insert(placement.role)
            selectSoundClip(nil)
        } else {
            selectSoundClip(placement.key)
        }
    }

    func cueStudioClip(_ placement: SoundClipPlacement) {
        inspectStudioClip(placement)
        playing = false
        time = clampedTime(placement.clip.audibleStart)
        followPlayhead()
    }
}

private struct StudioClips: View {
    let doc: EditorDocument
    @State private var query = ""
    @State private var here = false
    @State private var underPlayhead: Set<SoundClipKey> = []

    var body: some View {
        let clips = doc.soundStemLayout().rows.flatMap(\.placements).sorted {
            ($0.clip.start, $0.key.stableSortKey) < ($1.clip.start, $1.key.stableSortKey)
        }
        let visible = clips.filter { (!here || underPlayhead.contains($0.key)) && $0.matchesSearch(query) }
        VStack(spacing: 0) {
            if clips.isEmpty {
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
                EditorSearchField(placeholder: "Find a clip or track", query: $query)
                    .onSubmit { if let first = visible.first { doc.inspectStudioClip(first) } }
                    .padding(.horizontal, 8).padding(.top, 8)
                HStack(spacing: 5) {
                    Text("\(visible.count) \(visible.count == 1 ? "clip" : "clips")")
                        .font(UI.small.weight(.medium)).foregroundStyle(UI.dim).monospacedDigit()
                    Spacer()
                    Button {
                        here.toggle()
                    } label: {
                        Label(
                            "At playhead",
                            systemImage: here
                                ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
                        )
                        .font(UI.small).foregroundStyle(here ? UI.text : UI.label2)
                        .padding(.horizontal, 5).frame(height: 24)
                        .background(here ? UI.selected : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityAddTraits(here ? .isSelected : [])
                        .help("Show clips that overlap the playhead, including muted clips")
                }.padding(.horizontal, 10).padding(.vertical, 5)
                Hairline()
                if visible.isEmpty {
                    VStack(spacing: 8) {
                        Text(here && underPlayhead.isEmpty ? "No clips at this position" : "No matching clips")
                            .font(UI.small).foregroundStyle(UI.label2)
                        Button("Show all clips") {
                            query = ""; here = false
                        }
                        .buttonStyle(PillButtonStyle(compact: true))
                    }.padding(.top, 22)
                    Spacer()
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(visible) { clip in
                                    StudioClipRow(
                                        doc: doc, placement: clip, atPlayhead: underPlayhead.contains(clip.key)
                                    )
                                    .id(clip.key)
                                }
                            }.padding(5)
                        }
                        .onChange(of: doc.selectedSound, initial: true) { _, id in
                            if let key = doc.soundClipKey(forSelection: id) { reader.scrollTo(key) }
                        }
                    }
                }
                Hairline()
                HStack {
                    Button("Import…") { doc.importSound() }.buttonStyle(PillButtonStyle(compact: true))
                    Spacer()
                    if doc.soloSound != nil || doc.soundStudio.soloStem != nil {
                        Button("Clear solo") { doc.clearAnySolo() }.buttonStyle(PillButtonStyle(compact: true))
                    } else {
                        Label("Solo", systemImage: "headphones").foregroundStyle(UI.dim).font(UI.small)
                            .help("Use headphones beside a clip to hear it alone during playback")
                    }
                }.padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { StudioClipCursor(clock: doc.clock, clips: clips, active: $underPlayhead) }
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
    @State private var hover = false

    var body: some View {
        let p = placement
        let id = p.key.selectionId
        let selected = id != nil && doc.selectedSound == id
        let tint = SoundStemStyle.tint(for: p.role)
        let muted = p.isMissingMedia || p.isAudiblySuppressed
        let interval = "\(TransportBar.timecode(p.clip.audibleStart)) – \(TransportBar.timecode(p.clip.audibleEnd))"
        HStack(spacing: 4) {
            Button {
                doc.inspectStudioClip(p)
            } label: {
                HStack(spacing: 8) {
                    Image(
                        systemName: p.isMissingMedia ? "exclamationmark.triangle" : SoundStemStyle.symbol(for: p.role)
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.isMissingMedia ? UI.warning : tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(atPlayhead && !muted ? 0.17 : 0.06), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(p.displayName).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                                .truncationMode(.middle)
                            if atPlayhead {
                                Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(tint)
                                    .help("Overlaps the playhead")
                            }
                        }
                        Text(p.statusText ?? "\(p.role.title) · \(TransportBar.timecode(p.clip.audibleStart))")
                            .font(UI.small).foregroundStyle(muted ? UI.warning : UI.dim).monospacedDigit()
                    }.lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 43)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help(
                "\(p.ref.src)\n\(p.role.title) · \(interval)\nSelect without moving the playhead. Right-click for more actions."
            )
            .accessibilityLabel(
                "\(p.displayName), \(p.role.title), \(p.statusText ?? interval)\(atPlayhead ? ", at playhead" : "")"
            )
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let id {
                let solo = doc.soloSound == id
                IconButton(
                    symbol: "headphones", help: solo ? "Clear solo" : "Listen to this clip alone during playback",
                    active: solo
                ) {
                    doc.toggleClipSolo(id)
                }
                .accessibilityLabel(solo ? "Stop soloing \(p.displayName)" : "Solo \(p.displayName)")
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
        .onHover { hover = $0 }
        .contextMenu {
            Button("Go to clip start") { doc.cueStudioClip(p) }
            Button("Select clip range") { doc.setSoundRange(from: p.clip.audibleStart, to: p.clip.audibleEnd) }
                .disabled(p.clip.audibleEnd <= p.clip.audibleStart)
            Divider()
            Button(p.isMutedByClip ? "Unmute clip" : "Mute clip") {
                doc.editSoundClip(p.key) { $0.mute = $0.mute == true ? nil : true }
            }
        }
    }
}
