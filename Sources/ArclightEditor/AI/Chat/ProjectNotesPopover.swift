import ArclightCore
import SwiftUI

struct ProjectNotesButton: View {
    let project: URL
    @State private var popover = false
    @State private var text = ""
    @State private var has = false

    var body: some View {
        IconButton(
            symbol: has ? "note.text" : "note.text.badge.plus",
            help: "Project notes: the script, rules, models to use — sent to the AI with every message, in every chat",
            active: has || popover
        ) {
            text = ProjectNotes.read(project) ?? ""
            popover.toggle()
        }
        .onAppear { has = ProjectNotes.read(project) != nil }
        .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
            ProjectNotesEditor(project: project, text: $text, onSave: { has = $0 }) { popover = false }
        }
    }
}

struct ProjectNotesEditor: View {
    let project: URL
    @Binding var text: String
    var onSave: (Bool) -> Void = { _ in }
    let close: () -> Void

    @State private var saveError: String?
    @State private var original: String?

    private func save(dismiss: Bool = true) {
        guard text.count <= ProjectNotes.maxLength else { return }
        guard (try? ProjectNotes.load(project)) == (original ?? "") else {
            saveError = "Notes changed in another window or chat. Copy your edits and reopen to merge them."
            return
        }
        do {
            try ProjectNotes.write(text, project: project)
            original = ProjectNotes.read(project)
            onSave(original != nil)
            if dismiss { close() }
        } catch { saveError = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Project notes").font(.system(size: 13, weight: .semibold)).foregroundStyle(UI.text)
            Text(
                "Shared across chats and models in this project. Ask the AI to remember a rule, or edit it here. For example, “Hold each title for two seconds.”"
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text).font(UI.font).foregroundStyle(UI.text).scrollContentBackground(.hidden)
                .padding(6).frame(height: 260)
                .background(RoundedRectangle(cornerRadius: 7).fill(UI.field))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.fieldBorder))
            if let saveError {
                Text(saveError).foregroundStyle(UI.danger).font(UI.small).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text("\(text.count) / \(ProjectNotes.maxLength)").font(UI.monoSmall)
                    .foregroundStyle(text.count > ProjectNotes.maxLength ? UI.danger : UI.faint)
                Spacer()
                Button("Done") {
                    save()
                }
                .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction).disabled(
                    text.count > ProjectNotes.maxLength)
            }
        }
        .popoverChrome(width: 440).onAppear { original = ProjectNotes.read(project) }
        .onDisappear { if text != (original ?? "") { save(dismiss: false) } }
    }
}
