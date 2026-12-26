import AppKit
import ArclightCore
import SwiftUI

struct AssetsPanel: View {
    let doc: EditorDocument
    @Preference(Pref.assetsCollapsed) private var collapsedRaw = ""

    @State private var filter = "In use"
    @State private var query = ""
    @State private var index = AssetIndex()
    @State private var refresh = 0
    @State private var used = Set<String>()
    @State private var searchCollapsed = Set<String>()
    @State private var preview = AssetAudioPreview()

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let searching = !term.isEmpty
        let matches: (String) -> Bool = { !searching || $0.localizedCaseInsensitiveContains(term) }
        let images = index.images.filter { visible($0, used) && matches($0.lastPathComponent) }
        let videos = index.videos.filter { visible($0, used) && matches($0.lastPathComponent) }
        let audio = index.audio.filter { visible($0, used) && matches($0.lastPathComponent) }
        let fonts = index.fonts.filter { matches($0.lastPathComponent) }
        let symbols = index.symbols.filter { matches($0.id) || matches($0.name) || matches($0.pack) }
        let templates = index.templates.filter { matches($0.template.name) }
        let version = doc.libraryVersion
        let media = MediaSnapshot(doc)
        VStack(spacing: 0) {
            SectionHeader(
                title: "Assets",
                trailing: AnyView(
                    HStack(spacing: 4) {
                        IconButton(symbol: "arrow.clockwise", help: "Refresh assets") { refresh += 1 }
                        IconButton(symbol: "square.and.arrow.down", help: "Import files…") {
                            doc.importAssetsWithPanel()
                        }
                    }))
            Hairline()
            EditorSearchField(placeholder: "Search assets", query: $query)
                .padding(.horizontal, 7).padding(.top, 7)
            AnimatedTabs(options: ["In use", "Unused", "All"], selection: $filter, fill: true) { $0 }
                .padding(6).help("Filter video, images and audio. Unused files stay in your project.")
            TabPage(selection: filter) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if searching && videos.isEmpty && images.isEmpty && audio.isEmpty && fonts.isEmpty
                            && symbols.isEmpty
                            && templates.isEmpty
                        {
                            Text("No matches in this filter. Try All or another name.").font(UI.small).foregroundStyle(
                                UI.dim
                            ).padding(12)
                        }
                        if !videos.isEmpty {
                            section("Video", count: videos.count) {
                                ForEach(videos, id: \.self) { file in
                                    Menu {
                                        Button("Score with original audio") {
                                            doc.importMovie(file, includeAudio: true)
                                        }
                                        Button("Score without original audio") {
                                            doc.importMovie(file, includeAudio: false)
                                        }
                                    } label: {
                                        Label(file.lastPathComponent, systemImage: "film").lineLimit(1)
                                    }
                                    .help("Open in an empty scene or add a scene for this video")
                                }
                            }
                        }
                        section("Images", count: images.count) { ImagesSection(doc: doc, files: images) }
                        section("Audio", count: audio.count) { AudioSection(doc: doc, files: audio, preview: preview) }
                        section("Fonts", count: fonts.count) { FontsSection(files: fonts) }
                        section("Symbols", count: symbols.count) { SymbolsSection(doc: doc, all: symbols) }
                        section("Templates", count: templates.count) { TemplatesSection(doc: doc, files: templates) }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .background(UI.panel)
        .onDisappear { preview.stop() }
        .onChange(of: doc.leftTab) { _, tab in
            if tab != "assets" { preview.stop() }
        }
        .onChange(of: doc.playing) { _, playing in
            if playing { preview.stop() }
        }
        .task(id: [version, refresh]) {
            let project = doc.url
            let updated = await Task.detached(priority: .utility) { AssetIndex(project: project) }.value
            guard !Task.isCancelled else { return }
            index = updated
        }
        .task(id: UsageKey(media: media, version: version, refresh: refresh)) {
            // Coalesce a burst of layer edits, including live drags.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let names = await Task.detached(priority: .utility) { media.inventory().used }.value
            if !Task.isCancelled { used = names }
        }
        .onChange(of: query) { _, _ in searchCollapsed.removeAll() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh += 1
        }
        .onChange(of: doc.assetImportCount) { _, _ in
            filter = "All"; query = ""; refresh += 1
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    if let u { DispatchQueue.main.async { doc.importAssets([u]) } }
                }
            }
            return true
        }
    }

    private func visible(_ url: URL, _ used: Set<String>) -> Bool {
        filter == "All" || used.contains(url.lastPathComponent) == (filter == "In use")
    }

    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: ",").map(String.init)) }

    @ViewBuilder private func section<C: View>(_ title: String, count: Int, @ViewBuilder content: () -> C) -> some View
    {
        if query.isEmpty || count > 0 {
            let open = !(query.isEmpty ? collapsed : searchCollapsed).contains(title)
            Button {
                var c = query.isEmpty ? collapsed : searchCollapsed
                if open { c.insert(title) } else { c.remove(title) }
                if query.isEmpty { collapsedRaw = c.sorted().joined(separator: ",") } else { searchCollapsed = c }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(UI.faint).frame(width: 10)
                    SmallCapsLabel(title)
                    Spacer()
                    Text("\(count)").font(UI.monoSmall).foregroundStyle(UI.faint)
                }
                .padding(.horizontal, 12).frame(height: 30).hitArea()
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            if open { content().padding(.horizontal, 10).padding(.bottom, 10) }
            Hairline()
        }
    }
}

private struct UsageKey: Equatable {
    let media: MediaSnapshot
    let version: Int
    let refresh: Int
}

private struct AssetIndex {
    var images: [URL] = []
    var videos: [URL] = []
    var audio: [URL] = []
    var fonts: [URL] = []
    var symbols: [Symbols.Info] = []
    var templates: [LibraryModel.TemplateFile] = []

    init() {}
    init(project: URL) {
        let assets = project.appendingPathComponent(ProjectLayout.assets)
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: assets, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for file in files.sorted(by: {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }) {
            switch LibraryModel.AssetKind.classify(file) {
            case .image: images.append(file)
            case .video: videos.append(file)
            case .audio: audio.append(file)
            default: break
            }
        }
        fonts = LibraryModel.files(.font, in: project)
        symbols = Symbols.all(project: project)
        templates = LibraryModel.templateFiles(project: project)
    }
}
