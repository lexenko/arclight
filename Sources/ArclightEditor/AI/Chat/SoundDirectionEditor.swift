import ArclightCore
import SwiftUI

struct ProjectDirectionButton: View {
    let doc: EditorDocument
    @State private var shown = false
    @State private var audio = false

    var body: some View {
        Menu {
            if !doc.isThumbnail {
                Button("Sound direction…") {
                    audio = true; shown = true
                }
            }
            Button("Visual style…") {
                audio = false; shown = true
            }
        } label: {
            Label("Direction", systemImage: "slider.horizontal.3")
        }.menuStyle(.borderlessButton).fixedSize().help("Project sound and visual preferences")
            .fastPopover(isPresented: $shown, edge: .bottom, align: .trailing) {
                if audio {
                    SoundDirectionEditor(doc: doc) { shown = false }
                } else {
                    VisualStyleEditor(doc: doc) { shown = false }
                }
            }
    }
}

struct SoundDirectionEditor: View {
    let doc: EditorDocument
    let close: () -> Void
    @State private var value = AudioDirection()
    @State private var loaded: AudioDirection?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sound direction", systemImage: "waveform").font(UI.font.weight(.semibold))
            Text("Guides future sound work across this project. Existing clips and exports stay unchanged.")
                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            option("Music", $value.music, options: AudioDirection.Music.allCases)
            option("Character", $value.character, options: AudioDirection.Character.allCases)
            option("Space", $value.space, options: AudioDirection.Space.allCases)
            option("Intensity", $value.intensity, options: SoundIntensity.allCases)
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
                    value.music = nil; value.space = nil; value.character = nil; value.intensity = nil
                }.help("Reset these four choices and keep your notes")
                Spacer()
                Button("Cancel", action: close)
                Button("Save") { save() }.buttonStyle(PillButtonStyle(primary: true))
            }.buttonStyle(PillButtonStyle(compact: true))
        }.popoverChrome(width: 380)
            .onAppear {
                loaded = doc.store.project.audioDirection
                value = loaded ?? AudioDirection()
            }
    }

    private func option<T: Hashable & RawRepresentable>(
        _ name: String, _ binding: Binding<T?>, options: [T]
    ) -> some View where T.RawValue == String {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
            AnimatedTabs(options: [nil] + options.map { Optional($0) }, selection: binding, fill: true) {
                $0?.rawValue.capitalized ?? "Auto"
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
