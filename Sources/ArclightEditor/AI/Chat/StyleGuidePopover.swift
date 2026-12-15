import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

struct VisualStyleButton: View {
    let doc: EditorDocument
    var compact = false
    @State private var popover = false
    @State private var activeName: String?

    var body: some View {
        Button {
            refresh(); popover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "paintpalette")
                if !compact { Text(activeName ?? "Set style").lineLimit(1).frame(maxWidth: 94) }
            }.font(UI.small.weight(.medium)).foregroundStyle(activeName == nil ? UI.accent : UI.text)
                .padding(.horizontal, 7).frame(height: 24).background(UI.raised, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).help("Visual Style · references, colors, fonts and motion for every scene")
            .onReceive(NotificationCenter.default.publisher(for: .styleSaved)) { _ in refresh() }
            .onAppear { refresh() }
            .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
                VisualStyleEditor(doc: doc, onSave: { activeName = $0 }) { popover = false }
            }
    }

    private func refresh() {
        activeName = StyleLibrary.readProject(doc.url).map { $0.name.isEmpty ? "Active" : $0.name }
    }
}

struct VisualStyleEditor: View {
    let doc: EditorDocument
    var onSave: (String?) -> Void = { _ in }
    let close: () -> Void

    @State private var style = StyleProfile()
    @State private var avoidText = ""
    @State private var presets: [StyleProfile] = []
    @State private var presetPopover = false
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Menu("Start from a style…") {
                        ForEach(Self.starters) { starter in
                            Button(starter.name) {
                                style.name = starter.name
                                style.medium = starter.medium
                                style.palette = starter.palette
                                style.motion = starter.motion
                            }
                        }
                    }.fixedSize()
                    field("Name", placeholder: "e.g. 1920s Berlin Woodcut", text: $style.name)
                    field(
                        "Medium & texture",
                        placeholder: "e.g. Carved woodcut engraving, drypoint hatching on paper",
                        text: $style.medium)
                    field(
                        "Palette",
                        placeholder: "e.g. Deep black #000000, warm ivory #F2EAD8, burnt orange accent",
                        text: $style.palette)
                    field(
                        "Composition & light",
                        placeholder: "e.g. Broken perspective, oblique light beams, stark shadows",
                        text: $style.composition)
                    field(
                        "Motion feel",
                        placeholder: "e.g. Separate cut-out planes, dramatic shadow reveals, zero infographic slides",
                        text: $style.motion)
                    field(
                        "Image prompt prefix",
                        placeholder: "Prepended to generated illustrations",
                        text: $style.promptPrefix)
                    field(
                        "Avoid (comma-separated)",
                        placeholder: "e.g. neon gradients, flat silhouettes, glossy 3D, captions",
                        text: $avoidText)
                    referencesSection
                    ThemeEditor(doc: doc)
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 340)

            if let statusMessage {
                Text(statusMessage).font(UI.small).foregroundStyle(UI.success)
            }
            footer
        }
        .popoverChrome(width: 440)
        .onAppear { load() }
        .onDisappear { saveProjectStyle() }
    }

    static let starters = [
        StyleProfile(
            id: "press", name: "Woodcut", medium: "Carved hatching on rough paper", palette: "Ivory, ink, burnt orange",
            motion: "Stepped cutout poses and layered parallax"),
        StyleProfile(
            id: "glass", name: "Studio glass", medium: "Translucent glass with soft rim light",
            palette: "Cobalt, silver, charcoal", motion: "Damped rotations and gliding reflections"),
        StyleProfile(
            id: "ink", name: "Line study", medium: "Fine technical pen", palette: "Warm white, graphite, vermilion",
            motion: "Sequential line draws and match cuts"),
    ]

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Visual style").font(.system(size: 13, weight: .semibold)).foregroundStyle(UI.text)
                Spacer()
                if !presets.isEmpty {
                    FieldButton(spacing: 5, height: 24) {
                        presets = StyleLibrary.all()
                        presetPopover.toggle()
                    } label: {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: 10)).foregroundStyle(UI.dim)
                        Text("Load saved style").font(UI.small).foregroundStyle(UI.text)
                    }
                    .fixedSize()
                    .fastPopover(isPresented: $presetPopover, edge: .bottom, align: .trailing) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(presets) { p in
                                OptionRow(
                                    title: p.name,
                                    detail: p.summary.isEmpty ? p.medium : p.summary,
                                    on: p.id == style.id && !style.id.isEmpty
                                ) {
                                    applyPreset(p)
                                    presetPopover = false
                                }
                            }
                        }
                        .padding(6)
                        .frame(width: 260)
                    }
                }
            }
            Text(
                "Sent to the AI in every chat of this project, and savable to your global library to carry illustration style into future projects."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var referencesSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SmallCapsLabel("Reference images")
                Spacer()
                Button("+ Add image…") { pickReference() }
                    .buttonStyle(HoverButtonStyle(name: "add style ref", height: 22))
            }
            if style.references.isEmpty {
                Text("None yet — approved style frames or attached illustrations appear here.")
                    .font(UI.small).foregroundStyle(UI.faint)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(style.references, id: \.self) { ref in
                            refChip(ref)
                        }
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private func refChip(_ ref: String) -> some View {
        let img = NSImage(contentsOf: doc.assets.appendingPathComponent(ref))
        return HStack(spacing: 5) {
            if let img {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 24, height: 24).clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: "photo").font(.system(size: 10)).foregroundStyle(UI.faint)
                    .frame(width: 24, height: 24)
            }
            Text(ref).font(.system(size: 10.5)).foregroundStyle(UI.label2).lineLimit(1).frame(maxWidth: 110)
            Button {
                style.references.removeAll { $0 == ref }
            } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(UI.dim)
            }
            .buttonStyle(.plain).cursor(.pointingHand)
        }
        .padding(.leading, 4).padding(.trailing, 6).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.border))
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Button("Save to library") { saveToLibrary() }
                .buttonStyle(PillButtonStyle())
                .disabled(currentDraft().isEmpty || currentDraft().name.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Save this style (and its reference images & theme) for use in new projects")
            if !currentDraft().isEmpty {
                Button("Clear") {
                    style = StyleProfile()
                    avoidText = ""
                    try? StyleLibrary.writeProject(nil, project: doc.url)
                    onSave(nil)
                }
                .buttonStyle(HoverButtonStyle(name: "clear visual style", height: 28))
            }
            Spacer()
            Button("Done") {
                saveProjectStyle()
                close()
            }
            .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
            ThemedTextField(placeholder: placeholder, text: text)
        }
    }

    private func load() {
        presets = StyleLibrary.all()
        if let cur = StyleLibrary.readProject(doc.url) {
            style = cur
            avoidText = cur.avoid.joined(separator: ", ")
        } else {
            style = StyleProfile()
            avoidText = ""
        }
    }

    private func currentDraft() -> StyleProfile {
        var next = style
        next.avoid =
            avoidText
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return next
    }

    private func saveProjectStyle() {
        let draft = currentDraft()
        try? StyleLibrary.writeProject(draft, project: doc.url)
        NotificationCenter.default.post(name: .styleSaved, object: nil)
        let saved = StyleLibrary.readProject(doc.url)
        onSave(saved.map { $0.name.isEmpty ? "Active" : $0.name })
    }

    private func saveToLibrary() {
        var draft = currentDraft()
        if !doc.project.theme.isEmpty {
            draft.themeTokens = doc.project.theme
        }
        guard let saved = try? StyleLibrary.saveToLibrary(draft, fromProject: doc.url) else { return }
        style = saved
        try? StyleLibrary.writeProject(saved, project: doc.url)
        presets = StyleLibrary.all()
        onSave(saved.name)
        statusMessage = "Saved “\(saved.name)” to library"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { statusMessage = nil }
    }

    private func applyPreset(_ p: StyleProfile) {
        guard let applied = try? StyleLibrary.applyToProject(p.id, store: doc.store, mergeTheme: false) else { return }
        style = applied.style
        avoidText = applied.style.avoid.joined(separator: ", ")
        if let tokens = p.themeTokens, !tokens.isEmpty {
            doc.replaceTheme(doc.project.theme.merging(tokens) { _, new in new })
        }
        doc.notedProjectWrite()
        onSave(applied.style.name)
        statusMessage = "Applied “\(applied.style.name)”"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { statusMessage = nil }
    }

    private func pickReference() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.allowedContentTypes = [.image]
        p.prompt = "Add"
        guard p.runModal() == .OK else { return }
        for u in p.urls {
            if let name = try? doc.store.importAsset(from: u), !style.references.contains(name) {
                style.references.append(name)
            }
        }
        doc.notedProjectWrite()
        saveProjectStyle()
    }
}
