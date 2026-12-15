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
            }
        }.buttonStyle(PillButtonStyle(compact: true)).help(
            "Visual Style · references, colors, fonts and motion for every scene"
        )
        .onReceive(NotificationCenter.default.publisher(for: .styleSaved)) { _ in refresh() }
        .onAppear { refresh() }
        .onChange(of: doc.chat.running) { _, running in if !running { refresh() } }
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

    @State private var details = false
    @State private var loaded = StyleProfile()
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
                    field(
                        "Describe the look", placeholder: "Warm ink on paper, with slow camera moves",
                        text: $style.summary)
                    HStack(spacing: 6) {
                        ForEach(Self.starters) { starter in
                            Button(starter.name) {
                                style.name = starter.name
                                style.medium = starter.medium
                                style.palette = starter.palette
                                style.motion = starter.motion
                                style.summary = starter.medium + " · " + starter.palette
                            }.buttonStyle(PillButtonStyle(compact: true)).help(starter.medium)
                        }
                    }
                    referencesSection
                    Hairline()
                    Button {
                        withMotion(Motion.snappy) { details.toggle() }
                    } label: {
                        Label(
                            details ? "Hide details" : "Edit details",
                            systemImage: details ? "chevron.up" : "chevron.down")
                    }.buttonStyle(PillButtonStyle(compact: true))
                    if details {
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
                            placeholder:
                                "e.g. Separate cut-out planes, dramatic shadow reveals, zero infographic slides",
                            text: $style.motion)
                        field(
                            "Image prompt prefix",
                            placeholder: "Prepended to generated illustrations",
                            text: $style.promptPrefix)
                        field(
                            "Avoid (comma-separated)",
                            placeholder: "e.g. neon gradients, flat silhouettes, glossy 3D, captions",
                            text: $avoidText)
                    }
                    ThemeEditor(doc: doc)
                }
                .padding(.vertical, 2)
            }
            .frame(height: details ? 334 : 256)

            if let statusMessage {
                Text(statusMessage).font(UI.small).foregroundStyle(UI.label2)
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
                "Choose a starting look, describe it, or add a reference. Ask AI drafts a request in chat for you to review."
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
                    .buttonStyle(PillButtonStyle(compact: true))
            }
            if style.references.isEmpty {
                Text("Optional · add an example for the AI to follow.")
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
            Button {
                guard saveProjectStyle() else { return }
                close()
                doc.chat.insert(
                    "Help me set the visual style for this project. Inspect the current scenes, script and any style references. Propose a look with a palette, lighting and motion. After I approve, save the details with style_set for all scenes. Do not change the scenes yet."
                )
                DispatchQueue.main.async { doc.openChatWindow() }
            } label: {
                Label("Ask AI", systemImage: "sparkles")
            }.buttonStyle(PillButtonStyle()).help("Prepare a message in chat without sending it")
            Button("Save to library") { saveToLibrary() }
                .buttonStyle(PillButtonStyle())
                .disabled(
                    currentDraft().isEmpty
                        || currentDraft().name.trimmingCharacters(in: .whitespaces).isEmpty && style.summary.isEmpty
                )
                .help("Save this style (and its reference images & theme) for use in new projects")
            if !currentDraft().isEmpty {
                Button("Clear") {
                    style = StyleProfile()
                    avoidText = ""
                    saveProjectStyle()
                }
                .buttonStyle(HoverButtonStyle(name: "clear visual style", height: 28))
            }
            Spacer()
            Button("Done") {
                if saveProjectStyle() { close() }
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
            loaded = cur
            style = cur
            avoidText = cur.avoid.joined(separator: ", ")
        } else {
            style = StyleProfile()
            loaded = style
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

    @discardableResult private func saveProjectStyle() -> Bool {
        let draft = currentDraft()
        guard draft != loaded else { return true }
        guard StyleLibrary.readProject(doc.url) == (loaded.isEmpty ? nil : loaded) else {
            statusMessage = "Style changed elsewhere. Reopen to see the latest version."
            return false
        }
        do { try StyleLibrary.writeProject(draft, project: doc.url) } catch {
            statusMessage = "Could not save the project style."; return false
        }
        NotificationCenter.default.post(name: .styleSaved, object: nil)
        let saved = StyleLibrary.readProject(doc.url)
        loaded = saved ?? StyleProfile()
        style = loaded
        onSave(saved.map { $0.name.isEmpty ? "Active" : $0.name })
        return true
    }

    private func saveToLibrary() {
        var draft = currentDraft()
        if draft.name.isEmpty { draft.name = String(draft.summary.prefix(40)) }
        if !doc.project.theme.isEmpty {
            draft.themeTokens = doc.project.theme
        }
        guard let saved = try? StyleLibrary.saveToLibrary(draft, fromProject: doc.url) else { return }
        style = saved
        try? StyleLibrary.writeProject(saved, project: doc.url)
        loaded = StyleLibrary.readProject(doc.url) ?? saved
        style = loaded
        NotificationCenter.default.post(name: .styleSaved, object: nil)
        presets = StyleLibrary.all()
        onSave(saved.name)
        statusMessage = "Saved “\(saved.name)” to library"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { statusMessage = nil }
    }

    private func applyPreset(_ p: StyleProfile) {
        guard let applied = try? StyleLibrary.applyToProject(p.id, store: doc.store, mergeTheme: false) else { return }
        loaded = StyleLibrary.readProject(doc.url) ?? applied.style
        style = loaded
        NotificationCenter.default.post(name: .styleSaved, object: nil)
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
