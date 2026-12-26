import ArclightCore
import SwiftUI

struct ProjectDirectionButton: View {
    let doc: EditorDocument
    private enum Page { case choices, sound, visual }
    @State private var shown = false
    @State private var page = Page.choices

    var body: some View {
        HeaderChip(raised: true, active: shown) {
            page = doc.isThumbnail ? .visual : .choices
            shown.toggle()
        } label: {
            Label("Direction", systemImage: "slider.horizontal.3").font(UI.small)
        }
        .fixedSize()
        .help("Project sound and visual preferences")
        .fastPopover(isPresented: $shown, edge: .bottom, align: .trailing) {
            switch page {
            case .choices:
                VStack(spacing: 1) {
                    PopoverMenuRow(title: "Sound direction", symbol: "waveform", hasSubmenu: true) { page = .sound }
                    PopoverMenuRow(title: "Visual style", symbol: "paintpalette", hasSubmenu: true) { page = .visual }
                }.padding(6).frame(width: 198)
            case .sound:
                SoundDirectionEditor(doc: doc) { shown = false }
            case .visual:
                VisualStyleEditor(doc: doc) { shown = false }
            }
        }
    }
}

struct SoundDirectionEditor: View {
    let doc: EditorDocument
    var inline = false
    let close: () -> Void
    @State private var value = AudioDirection()
    @State private var loaded: AudioDirection?
    @State private var error: String?

    var body: some View {
        Group {
            if inline { form.padding(UI.inset) } else { form.popoverChrome(width: 380) }
        }.onAppear {
            loaded = doc.store.project.audioDirection
            value = loaded ?? AudioDirection()
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sound direction", systemImage: "waveform").font(UI.font.weight(.semibold))
            Text("Guides future sound work across this project. Existing clips and exports stay unchanged.")
                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            option("Music", $value.music, options: AudioDirection.Music.allCases)
            option("Character", $value.character, options: AudioDirection.Character.allCases)
            option("Space", $value.space, options: AudioDirection.Space.allCases)
            option("Listening perspective", $value.perspective, options: AudioDirection.Perspective.allCases)
            Text(value.perspective?.guidance ?? "Let the director choose whose experience we hear.")
                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            option("AI intensity", $value.intensity, options: SoundIntensity.allCases)
            TextField(
                "Keep, avoid or leave silent…",
                text: Binding(get: { value.notes ?? "" }, set: { value.notes = $0.isEmpty ? nil : $0 }), axis: .vertical
            )
            .textFieldStyle(.plain).lineLimit(2...4).padding(8).background(
                UI.field, in: RoundedRectangle(cornerRadius: 6))
            if let error {
                Text(error).font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            }
            Hairline()
            HStack {
                Button("Reset choices") {
                    value.perspective = nil; value.music = nil; value.space = nil; value.character = nil;
                    value.intensity = nil
                }.help("Reset choices and keep your notes")
                Spacer()
                Button("Cancel", action: close)
                Button("Save") { save() }.buttonStyle(PillButtonStyle(primary: true))
            }.buttonStyle(PillButtonStyle(compact: true))
        }
    }

    private func option<T: Hashable & RawRepresentable>(
        _ name: String, _ binding: Binding<T?>, options: [T]
    ) -> some View where T.RawValue == String {
        Group {
            if inline {
                HStack {
                    Text(name).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                    Spacer(minLength: 4)
                    ThemedPicker(
                        label: name, selection: binding, options: [nil] + options.map(Optional.some), stretch: true
                    ) { $0?.rawValue.capitalized ?? "Auto" }
                    .frame(width: 126)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                    AnimatedTabs(options: [nil] + options.map { Optional($0) }, selection: binding, fill: true) {
                        $0?.rawValue.capitalized ?? "Auto"
                    }
                }
            }
        }
    }

    private func save() {
        guard doc.store.project.audioDirection == loaded else {
            error = "Direction changed. Reopen to see the latest choices."; return
        }
        var project = doc.store.project
        project.audioDirection = value == AudioDirection() ? nil : value
        do {
            try project.validateSoundtrack()
            if project != doc.store.project {
                try doc.store.update(project: project)
                doc.refreshProject()
            }
            close()
        } catch { self.error = String(describing: error) }
    }
}
