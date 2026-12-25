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

/// Always-visible Sound Direction strip rendered directly above the Sound Studio timeline.
struct SoundDirectionStrip: View {
    let doc: EditorDocument
    @State private var editing = false

    private var direction: AudioDirection? { doc.project.audioDirection }

    private var summaryParts: [String] {
        guard let d = direction else { return [] }
        var out: [String] = []
        if let m = d.music { out.append("Music: \(m.rawValue.capitalized)") }
        if let c = d.character { out.append("Character: \(c.rawValue.capitalized)") }
        if let s = d.space { out.append("Space: \(s.rawValue.capitalized)") }
        if let p = d.perspective { out.append("Listener: \(p.rawValue.capitalized)") }
        if let i = d.intensity { out.append("AI intensity: \(i.rawValue.capitalized)") }
        return out
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "waveform").font(.system(size: 11, weight: .semibold)).foregroundStyle(UI.accent)
                Text("Sound Direction").font(UI.small.weight(.semibold)).foregroundStyle(UI.text)
            }
            .fixedSize()

            if summaryParts.isEmpty && (direction?.notes?.isEmpty ?? true) {
                Text("Auto · Choose music, space or whose experience we hear")
                    .font(UI.small).foregroundStyle(UI.faint).lineLimit(1).truncationMode(.tail)
            } else {
                Text(summaryParts.joined(separator: " · "))
                    .font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.tail)
                if let notes = direction?.notes, !notes.isEmpty {
                    Text("“\(notes)”")
                        .font(UI.small).foregroundStyle(UI.dim).lineLimit(1).truncationMode(.tail)
                }
            }

            Spacer(minLength: 6)

            Button("Edit") { editing.toggle() }
                .buttonStyle(PillButtonStyle(compact: true))
                .fastPopover(isPresented: $editing, edge: .bottom, align: .trailing) {
                    SoundDirectionEditor(doc: doc) { editing = false }
                }
        }
        .padding(.horizontal, 12).frame(height: 32)
        .background(UI.panel)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sound Direction")
        .accessibilityValue(
            summaryParts.isEmpty ? "Not set" : summaryParts.joined(separator: ", ")
        )
    }
}
