import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

struct MediaInventory {
    var used = Set<String>()
    var texts = Set<String>()
    var images = Set<String>()

    mutating func collect(_ value: JSONValue) {
        switch value {
        case .string(let path): used.insert((path as NSString).lastPathComponent)
        case .array(let values): for v in values { collect(v) }
        case .object(let values): for v in values.values { collect(v) }
        default: break
        }
    }

    mutating func add(_ nodes: [Node]) {
        for n in nodes {
            for (key, prop) in n.props where key != "text" { collect(prop.json) }
            if n.type == "text", let key = n.props["text"]?.json.string, !key.isEmpty { texts.insert(key) }
            if n.type == "image", let key = n.props["src"]?.json.string, !key.isEmpty { images.insert(key) }
        }
    }
}

struct MediaSnapshot: Equatable, Sendable {
    let scenes: [ArclightCore.Scene]
    let pages: [String: Thumbnail]
    let board: ArclightCore.Scene?
    let project: Project
    let url: URL

    init(_ doc: EditorDocument) {
        scenes = doc.scenes
        pages = doc.store.thumbnails
        board = doc.isThumbnail ? doc.scene : nil
        project = doc.project
        url = doc.url
    }

    func inventory() -> MediaInventory {
        var inventory = MediaInventory()
        for s in scenes {
            inventory.add(s.nodes)
            if let a = s.audio { inventory.collect(.string(a.src)) }
            for a in s.sounds ?? [] { inventory.collect(.string(a.src)) }
        }
        for page in pages.values {
            for board in page.artboards { inventory.add(board.nodes) }
        }
        if let board { inventory.add(board.nodes) }
        for value in project.theme.values { inventory.collect(value) }
        for v in project.languages.values { for path in v.images.values { inventory.collect(.string(path)) } }
        for path in StyleLibrary.readProject(url)?.references ?? [] { inventory.collect(.string(path)) }
        return inventory
    }
}

extension EditorDocument {
    func mediaInventory() -> MediaInventory { MediaSnapshot(self).inventory() }

    func changeLanguages(_ edit: (inout Project) -> Void) throws {
        var p = store.project
        edit(&p)
        try store.update(project: p)
        refreshProject()
    }
}

struct LanguageSettings: View {
    let doc: EditorDocument
    @State private var name = ""
    @State private var error = ""
    @State private var removing = false

    var body: some View {
        let project = doc.project
        VStack(alignment: .leading, spacing: 10) {
            if !project.languages.isEmpty {
                AnimatedTabs(
                    options: ["Original"] + project.languages.keys.sorted(),
                    selection: Binding(
                        get: { project.language ?? "Original" },
                        set: { value in
                            save { $0.language = value == "Original" ? nil : value }
                        })
                ) { $0 }
            }
            HStack {
                TextField("Language name, e.g. Spanish", text: $name)
                    .textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text).padding(7)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: 5))
                Button("Add") {
                    let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    save {
                        $0.languages[key] = LanguageVariant(); $0.language = key
                    }
                    if error.isEmpty { name = "" }
                }.buttonStyle(PillButtonStyle(compact: true)).disabled(!validName)
            }
            if let key = project.language, let variant = project.activeVariant {
                fields(key, variant).id(key)
                Button("Remove language…") { removing = true }.buttonStyle(PillButtonStyle(compact: true))
                    .confirmationDialog(
                        "Remove \(key) translations? Image files will be kept.", isPresented: $removing,
                        titleVisibility: .visible
                    ) {
                        Button("Remove", role: .destructive) {
                            save {
                                $0.languages[key] = nil; $0.language = nil
                            }
                        }
                    }
            }
            if !error.isEmpty { Text(error).font(UI.small).foregroundStyle(UI.warning) }
        }
    }

    private var validName: Bool {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty && key.count <= 40
            && !(["Original"] + Array(doc.project.languages.keys)).contains { $0.lowercased() == key.lowercased() }
    }

    private func fields(_ key: String, _ variant: LanguageVariant) -> some View {
        let inventory = doc.mediaInventory()
        return VStack(alignment: .leading, spacing: 8) {
            Text(
                "Replace matching text or images across scenes. Blank entries use the original. Edit original layers in the inspector."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            ForEach(inventory.texts.sorted(), id: \.self) { source in
                Text(source).font(UI.small).foregroundStyle(UI.label2).lineLimit(2).help(source)
                TextCommitField(text: variant.text[source] ?? "", multiline: true, placeholder: key) { value in
                    save { $0.languages[key]?.text[source] = value.isEmpty ? nil : value }
                }
            }
            ForEach(inventory.images.sorted(), id: \.self) { source in
                HStack {
                    VStack(alignment: .leading) {
                        Text(source).lineLimit(1).truncationMode(.middle)
                        if let file = variant.images[source] {
                            Text(file).lineLimit(1).truncationMode(.middle).foregroundStyle(UI.accent)
                        }
                    }.font(UI.small).foregroundStyle(UI.label2)
                    Spacer()
                    Button("Choose image…") { chooseImage(key, source) }.buttonStyle(PillButtonStyle(compact: true))
                    if variant.images[source] != nil {
                        IconButton(symbol: "xmark", help: "Use the original image") {
                            save { $0.languages[key]?.images[source] = nil }
                        }
                    }
                }
            }
        }
    }

    private func chooseImage(_ key: String, _ source: String) {
        guard let url = FilePicker.files([.image]).first else { return }
        do {
            let inProject =
                url.deletingLastPathComponent().standardizedFileURL == doc.store.assetsURL.standardizedFileURL
            let file = try doc.store.importAsset(
                from: url, name: inProject ? nil : UUID().uuidString + "-" + url.lastPathComponent)
            doc.libraryVersion += 1
            save { $0.languages[key]?.images[source] = file }
        } catch { self.error = error.localizedDescription }
    }

    private func save(_ change: (inout Project) -> Void) {
        do { try doc.changeLanguages(change); error = "" } catch { self.error = error.localizedDescription }
    }
}
