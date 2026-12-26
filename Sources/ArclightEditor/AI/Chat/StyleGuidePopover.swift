import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

struct VisualStyleEditor: View {
    let doc: EditorDocument
    var onSave: (String?) -> Void = { _ in }
    let close: () -> Void

    private enum Page: String, CaseIterable { case style = "Visual style", library = "Library", details = "Details" }
    @State private var page = Page.style
    @FocusState private var focused: Bool
    @State private var loaded = StyleProfile()
    @State private var style = StyleProfile()
    @State private var avoidText = ""
    @State private var presets: [StyleProfile] = []
    @State private var statusMessage: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if saving {
                SeriesStyleForm(doc: doc, style: currentDraft()) { saved in
                    saving = false
                    guard let saved else { return }
                    presets = StyleLibrary.all()
                    page = .library
                    statusMessage = "Saved “\(saved.name)” for new projects."
                }
            } else {
                AnimatedTabs(options: Page.allCases, selection: $page, fill: true) { $0.rawValue }
                TabPage(selection: page) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch page {
                            case .style: overview
                            case .library: library
                            case .details: details
                            }
                        }.padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let statusMessage { Text(statusMessage).font(UI.small).foregroundStyle(UI.label2).lineLimit(2) }
                Hairline()
                footer
            }
        }
        // Keep the tab strip anchored even when the popover opens above its button.
        .frame(height: 308, alignment: .top)
        .popoverChrome(width: 400)
        .onAppear { load() }
        .onDisappear { saveProjectStyle() }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How should this project look?").font(UI.font.weight(.medium)).foregroundStyle(UI.text)
            TextEditor(text: $style.summary)
                .scrollContentBackground(.hidden).font(UI.font).foregroundStyle(UI.text)
                .focused($focused).padding(6).frame(height: style.references.isEmpty ? 128 : 88)
                .background(UI.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .topLeading) {
                    if style.summary.isEmpty {
                        Text("Warm ink on paper, with slow camera moves").font(UI.font).foregroundStyle(UI.dim)
                            .padding(.horizontal, 11).padding(.vertical, 7).allowsHitTesting(false)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? UI.accent : UI.fieldBorder))
                .accessibilityLabel("Project style description")
            Button {
                pickReference()
            } label: {
                Label("Add reference image…", systemImage: "photo.badge.plus")
            }.buttonStyle(PillButtonStyle(compact: true))
            if !style.references.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { ForEach(style.references, id: \.self) { refChip($0) } }
                }
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !presets.isEmpty {
                Text("Saved styles").font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                ForEach(presets) { p in
                    OptionRow(
                        title: p.name, detail: p.summary.isEmpty ? p.medium : p.summary, on: p.id == style.id, swatch: p
                    ) {
                        applyPreset(p)
                    }
                }
                Hairline()
            }
            Text("Starting points").font(UI.font.weight(.medium)).foregroundStyle(UI.text)
            ForEach(Self.starters) { starter in
                OptionRow(title: starter.name, detail: starter.medium, on: starter.name == style.name) {
                    style.name = starter.name
                    style.medium = starter.medium
                    style.palette = starter.palette
                    style.motion = starter.motion
                    style.summary = starter.medium + " · " + starter.palette
                    page = .style
                }
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            ThemeEditor(doc: doc)
            styleField("Name", placeholder: "Woodcut", text: $style.name)
            styleField("Medium & texture", placeholder: "Ink on rough paper", text: $style.medium)
            styleField("Palette", placeholder: "Ivory, black and burnt orange", text: $style.palette)
            styleField("Composition & light", placeholder: "Wide shots, soft side light", text: $style.composition)
            styleField("Motion", placeholder: "Slow pans and soft transitions", text: $style.motion)
            styleField("Image prompt prefix", placeholder: "Start every image prompt with…", text: $style.promptPrefix)
            styleField("Avoid", placeholder: "Neon, gradients, glossy surfaces", text: $avoidText)
        }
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
                if style.references.first == ref { style.referenceType = nil }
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
            if page == .style && Pref.chatEnabled {
                Button {
                    guard saveProjectStyle() else { return }
                    close()
                    doc.chat.insert(
                        "Help me set the visual style for this project. Inspect the current scenes and any style references. Propose a look with a palette, lighting and motion. After I approve, save the details with style_set for all scenes. Do not change the scenes yet."
                    )
                    DispatchQueue.main.async { doc.openChatWindow() }
                } label: {
                    Label("Ask AI", systemImage: "sparkles")
                }.buttonStyle(PillButtonStyle()).help("Prepare a message in chat without sending it")
            }
            Button("Save as style…") {
                statusMessage = nil; saving = true
            }
            .buttonStyle(PillButtonStyle())
            .help("Reuse the current frame, theme and style in other projects")
            if page == .details && !currentDraft().isEmpty {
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

    private func applyPreset(_ p: StyleProfile) {
        let applied: (style: StyleProfile, importedRefs: [String])
        do { applied = try StyleLibrary.applyToProject(p.id, store: doc.store, mergeTheme: false) } catch {
            statusMessage = "\(error)"; return
        }
        loaded = StyleLibrary.readProject(doc.url) ?? applied.style
        style = loaded
        NotificationCenter.default.post(name: .styleSaved, object: nil)
        avoidText = applied.style.avoid.joined(separator: ", ")
        if let tokens = p.themeTokens, !tokens.isEmpty {
            doc.replaceTheme(doc.project.theme.merging(tokens) { _, new in new })
        }
        doc.notedProjectWrite()
        onSave(applied.style.name)
        page = .style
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

private func styleField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(label).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
        ThemedTextField(placeholder: placeholder, text: text)
    }
}

struct SeriesStyleForm: View {
    let doc: EditorDocument
    let style: StyleProfile
    let finish: (StyleProfile?) -> Void
    @State private var statusMessage: String?
    @State private var styleName = ""
    @State private var seriesNotes = ""
    @State private var still: CGImage?
    @State private var typeSample: String?
    @State private var includeStill = false
    @State private var includeGuide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView { saveForm.padding(.vertical, 2) }
            if let statusMessage { Text(statusMessage).font(UI.small).foregroundStyle(UI.warning).lineLimit(2) }
            Hairline()
            saveActions
        }.onAppear(perform: beginSaving)
    }

    private func beginSaving() {
        styleName = style.name.isEmpty ? doc.project.name : style.name
        seriesNotes = ""
        still = doc.scene.nodes.isEmpty ? nil : doc.preview(doc.scene, time: doc.viewTime, width: 1280)
        typeSample = StyleProfile.typography(
            doc.evaluate(), evaluator: doc.renderer.evaluator, canvas: doc.project.size(for: doc.scene))
        includeStill = still != nil
        includeGuide = !style.isEmpty && still == nil
    }

    private var saveForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Save a series style").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
            HStack(spacing: 12) {
                if let still {
                    Image(decorative: still, scale: 1).resizable().scaledToFit()
                        .frame(width: 116, height: 66).background(UI.bg).clipShape(RoundedRectangle(cornerRadius: 5))
                        .opacity(includeStill ? 1 : 0.4)
                }
                styleField("Name", placeholder: "Series name", text: $styleName)
            }
            styleField(
                "What should stay consistent?", placeholder: "Optional · type, colours, pacing…", text: $seriesNotes)
            if still != nil { ThemedCheckbox("Include this frame and its typography", isOn: $includeStill) }
            if !style.isEmpty { ThemedCheckbox("Include project style notes and references", isOn: $includeGuide) }
            Text("Saved locally with this project’s theme. Choose it under Series style when creating a project.")
                .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var saveActions: some View {
        HStack {
            Button("Cancel") { finish(nil) }.buttonStyle(PillButtonStyle())
            Spacer()
            Button("Save style") {
                var profile = includeGuide ? style : StyleProfile()
                profile.summary = [seriesNotes, profile.summary].filter { !$0.isEmpty }.joined(separator: "\n")
                do {
                    let saved = try StyleLibrary.saveSeries(
                        profile, named: styleName, from: doc.store,
                        frame: includeStill ? still : nil, typography: typeSample)
                    finish(saved)
                } catch { statusMessage = "\(error)" }
            }
            .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            .disabled(
                styleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || (!includeStill && !includeGuide
                        && seriesNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && doc.project.theme == Project.defaultTheme)
            )
        }
    }

}
