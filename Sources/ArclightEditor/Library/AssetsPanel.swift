import ArclightCore
import SwiftUI

struct AssetsPanel: View {
    let doc: EditorDocument
    @Preference(Pref.assetsCollapsed) private var collapsedRaw = ""

    @State private var filter = "In use"
    var body: some View {
        let _ = doc.libraryVersion
        let used = doc.mediaInventory().used
        let images = LibraryModel.files(.image, in: doc.url).filter { visible($0, used) }
        let audio = LibraryModel.files(.audio, in: doc.url).filter { visible($0, used) }
        VStack(spacing: 0) {
            SectionHeader(
                title: "Assets",
                trailing: AnyView(
                    IconButton(symbol: "square.and.arrow.down", help: "Import files…") { doc.importAssetsWithPanel() }))
            Hairline()
            AnimatedTabs(options: ["In use", "Unused", "All"], selection: $filter, fill: true) { $0 }
                .padding(6).help("Filter images and audio. Unused files stay in your project.")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    section("Images", count: images.count) { ImagesSection(doc: doc, files: images) }
                    section("Audio", count: audio.count) { AudioSection(doc: doc, files: audio) }
                    section("Fonts", count: LibraryModel.files(.font, in: doc.url).count) { FontsSection(doc: doc) }
                    section("Symbols", count: Symbols.all(project: doc.url).count) { SymbolsSection(doc: doc) }
                    section("Templates", count: LibraryModel.templateFiles(project: doc.url).count) {
                        TemplatesSection(doc: doc)
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .background(UI.panel)
        .onChange(of: doc.assetImportCount) { _, _ in filter = "All" }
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
        let open = !collapsed.contains(title)
        Button {
            var c = collapsed
            if open { c.insert(title) } else { c.remove(title) }
            collapsedRaw = c.sorted().joined(separator: ",")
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
