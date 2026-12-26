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
                EditorSearchField(placeholder: "Search included effects", query: $query)
                    .onSubmit {
                        guard !playing, let first = items.first, let url = StudioLibraryCatalog.file(first) else {
                            return
                        }
                        preview.toggle(url)
                    }
                    .help("Press Return to preview or stop the first result")
                HStack(spacing: 5) {
                    Picker("Family", selection: $family) {
                        Text("All families").tag("")
                        ForEach(StudioLibraryCatalog.families, id: \.family) { group in
                            Text(group.family.capitalized).tag(group.family)
                        }
                    }
                    .labelsHidden().lineLimit(1).frame(minWidth: 0, maxWidth: .infinity)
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
                LazyVStack(alignment: .leading, spacing: 2) {
                    guidance(items)
                    ForEach(items, id: \.id) { item in
                        row(item, hint: hint)
                    }
                }.padding(4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id([family, query])
            Hairline()
            VStack(spacing: 5) {
                HStack(spacing: 5) {
                    Button {
                        preview.stop()
                    } label: {
                        Image(systemName: "stop.fill").frame(width: 15)
                    }
                    .disabled(preview.playingURL == nil)
                    .accessibilityLabel("Stop preview").help("Stop preview")
                    Text("Preview").font(UI.small)
                    Slider(value: $audition.level, in: 0...1)
                        .accessibilityLabel("Preview volume")
                        .help("Only affects library playback")
                    Text("\(Int((audition.level * 100).rounded()))%").font(UI.monoSmall)
                        .frame(width: 30, alignment: .trailing)
                }
                if let hint {
                    Text(hint).font(UI.small).foregroundStyle(UI.label2)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(7)
        }
        .font(UI.font).foregroundStyle(UI.text).controlSize(.small).tint(UI.accent)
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

    private func row(_ item: SoundLibrary.Item, hint: String?) -> some View {
        let url = StudioLibraryCatalog.file(item)
        let active = url.map(preview.isPlaying) ?? false
        let failure = url.flatMap(preview.failure)
        return HStack(spacing: 4) {
            Button {
                if let url { preview.toggle(url) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: active ? "stop.fill" : "play.fill")
                        .font(UI.label).foregroundStyle(active ? UI.accent : UI.label2).frame(width: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(UI.small).lineLimit(2)
                        if url == nil {
                            Text("Recording missing").foregroundStyle(UI.warning)
                        } else if let failure {
                            Text(failure).foregroundStyle(UI.warning)
                        } else {
                            HStack(spacing: 5) {
                                Text(SoundLibrary.family(of: item.id)?.capitalized ?? "Effect").lineLimit(1)
                                if let duration = item.duration {
                                    Text("\(duration, specifier: "%.2f")s").font(UI.monoSmall).fixedSize()
                                }
                            }.foregroundStyle(UI.label2)
                        }
                    }.font(UI.label).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).disabled(url == nil || playing)
            .accessibilityLabel("\(active ? "Stop" : "Preview") \(item.title)")
            .help(url == nil ? "Recording missing" : item.title)
            Button {
                preview.stop()
                StudioLibraryCatalog.add(item.id, to: doc)
            } label: {
                Image(systemName: "plus").frame(width: 15, height: 17)
            }
            .buttonStyle(PillButtonStyle(compact: true))
            .disabled(url == nil || hint != nil)
            .accessibilityLabel("Add \(item.title) at playhead")
            .help(url == nil ? "Recording missing" : hint ?? "Add \(item.title) at playhead")
        }
        .padding(5)
        .background(active ? UI.selected : Color.clear, in: RoundedRectangle(cornerRadius: 5))
    }
}
