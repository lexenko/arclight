import ArclightCore
import SwiftUI

struct StudioLibrary: View {
    let doc: EditorDocument
    @State private var query = ""
    @State private var family = ""
    @State private var audition = StudioLibraryAudition()

    private var preview: AssetAudioPreview { audition.preview }
    private var playing: Bool { doc.playing }

    var body: some View {
        let items = StudioLibraryCatalog.items(query: query, family: family)
        let hint = StudioLibraryCatalog.placementHint(doc)
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                EditorSearchField(placeholder: "Search sounds", query: $query)
                    .onSubmit {
                        guard !playing, let first = items.first, let url = StudioLibraryCatalog.file(first) else {
                            return
                        }
                        preview.toggle(url)
                    }
                    .help("Press Return to preview or stop the first result")
                HStack(spacing: 5) {
                    ThemedPicker(
                        label: "Sound family", selection: $family,
                        options: [""] + StudioLibraryCatalog.families.map(\.family),
                        stretch: true, align: .leading, width: 254
                    ) { $0.isEmpty ? "All families" : $0.capitalized }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    Button("Import…") {
                        preview.stop()
                        doc.importSound()
                    }
                    .buttonStyle(PillButtonStyle(primary: doc.soundTrackCount == 0, compact: true))
                    .disabled(hint != nil)
                    .help(hint ?? "Choose an audio file to add at the playhead")
                }
            }.padding(7)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    guidance(items)
                    ForEach(StudioLibraryCatalog.sections(items), id: \.family) { group in
                        if family.isEmpty {
                            HStack {
                                SmallCapsLabel(group.family).lineLimit(1).minimumScaleFactor(0.86)
                                Spacer(minLength: 3)
                                Text("\(group.items.count)").font(UI.monoSmall).foregroundStyle(UI.faint)
                            }
                            .padding(.horizontal, 6).padding(.top, 9).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(group.items, id: \.id) { item in
                            LibrarySoundRow(item: item, preview: preview, playing: playing, hint: hint) {
                                preview.stop()
                                StudioLibraryCatalog.add(item.id, to: doc)
                            }
                        }
                    }
                }.padding(.leading, 5).padding(.trailing, 10).padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id([family, query])
            Hairline()
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    if preview.playingURL != nil {
                        IconButton(symbol: "stop.fill", help: "Stop preview", active: true) { preview.stop() }
                    } else {
                        Image(systemName: audition.level == 0 ? "speaker.slash" : "speaker.wave.2")
                            .font(UI.small).foregroundStyle(UI.dim).frame(width: 24, height: 22)
                            .accessibilityHidden(true)
                    }
                    Text("Preview").font(UI.small).foregroundStyle(UI.label2)
                    ThemedSlider(value: $audition.level, in: 0...1, step: 0.01)
                        .accessibilityLabel("Preview volume")
                        .help("Only affects library playback")
                    Text(audition.level.formatted(.percent.precision(.fractionLength(0))))
                        .font(UI.monoSmall).foregroundStyle(UI.dim).frame(width: 30, alignment: .trailing)
                }
                if let hint {
                    Text(hint).font(UI.small).foregroundStyle(UI.label2)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(7)
        }
        .font(UI.font).foregroundStyle(UI.text)
        .background(UI.panel)
        .onDisappear { preview.stop() }
        .onChange(of: query) { preview.stop() }
        .onChange(of: family) { preview.stop() }
        .onChange(of: doc.target) { preview.stop() }
        .onChange(of: doc.soundStudio.active) { preview.stop() }
        .onChange(of: doc.soundStudio.browserTab) { _, tab in if tab != .library { preview.stop() } }
        .onChange(of: playing) { if playing { preview.stop() } }
    }

    @ViewBuilder private func guidance(_ items: [SoundLibrary.Item]) -> some View {
        let banks = SoundLibrary.gestureBankMatches(for: query)
        if !SoundLibrary.localItems.contains(where: { $0.id.hasPrefix("foley-") }) {
            Text("The bundled Foley catalog is missing.").font(UI.small).foregroundStyle(UI.warning).padding(5)
        }
        if !banks.isEmpty {
            let names = banks.map { $0.id == "keys" ? "typing" : "tracing" }.joined(separator: " and ")
            Text("For \(names), use a timed gesture in Chat. Gesture banks aren’t individual effects.")
                .font(UI.small).foregroundStyle(UI.label2).padding(5)
        }
        if items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No included effects match these filters.").foregroundStyle(UI.label2)
                Button("Show all effects") {
                    family = ""; query = ""
                }
            }.padding(5)
        }
    }
}

private struct LibrarySoundRow: View {
    let item: SoundLibrary.Item
    let preview: AssetAudioPreview
    let playing: Bool
    let hint: String?
    let add: () -> Void
    @State private var hover = false

    var body: some View {
        let url = StudioLibraryCatalog.file(item)
        let active = url.map(preview.isPlaying) ?? false
        let failure = url.flatMap(preview.failure)
        let playable = url != nil && !playing
        let tint = active || hover && playable ? UI.focus : UI.dim
        HStack(spacing: 4) {
            Button {
                if let url { preview.toggle(url) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: active ? "stop.fill" : "play.fill")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(tint)
                        .frame(width: 23, height: 23)
                        .background(active ? UI.focus.opacity(0.16) : UI.raised, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(StudioLibraryCatalog.displayName(item)).font(UI.small.weight(.medium))
                            .foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
                        if let url {
                            if let failure {
                                Text(failure).font(UI.small).foregroundStyle(UI.warning)
                            } else if let duration = item.duration {
                                HStack(spacing: 7) {
                                    LibraryWaveform(url: url, duration: duration, tint: tint)
                                        .frame(maxWidth: 142).frame(height: 13)
                                    Text("\(duration, specifier: "%.2f")s")
                                        .font(.system(size: 10.5)).monospacedDigit()
                                        .foregroundStyle(UI.dim).fixedSize()
                                }
                            }
                        } else {
                            Text("Recording missing").font(UI.small).foregroundStyle(UI.warning)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44).hitArea()
            }
            .buttonStyle(.plain).cursor(playable ? .pointingHand : .arrow).disabled(!playable)
            .accessibilityLabel("\(active ? "Stop" : "Preview") \(item.title)")
            .help(url == nil ? "Recording missing" : item.title)
            IconButton(symbol: "plus", help: hint ?? "Add at playhead", action: add)
                .disabled(url == nil || hint != nil)
                .accessibilityLabel("Add \(item.title) at playhead")
                .help(url == nil ? "Recording missing" : hint ?? "Add \(item.title) at playhead")
        }
        .padding(.leading, 6).padding(.trailing, 2)
        .background(active ? UI.selected : hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 7))
        .onHover { hover = $0 }
    }
}

private struct LibraryWaveform: View {
    let url: URL
    let duration: Double
    let tint: Color
    @State private var peaks: [Float] = []

    var body: some View {
        StudioClipWaveform(
            clip: AudioClip(AudioRef(src: url.lastPathComponent), fileDuration: duration, sceneDuration: duration),
            peaks: peaks, tint: tint.opacity(0.76)
        )
        .task(id: url) {
            // Read the same local file we audition, off the main thread. SceneAudio
            // caches these small peak arrays and invalidates them with the WAV.
            let envelope = await Task.detached(priority: .utility) {
                let values = SceneAudio.peaks(url, buckets: 96)
                let maximum = max(0.05, values.max() ?? 0)
                return values.map { $0 / maximum }
            }.value
            if !Task.isCancelled { peaks = envelope }
        }
    }
}
