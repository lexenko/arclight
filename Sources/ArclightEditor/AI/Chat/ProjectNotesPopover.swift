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

    private func save() {
        try? ProjectNotes.write(text, project: project)
        onSave(ProjectNotes.read(project) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Project notes").font(.system(size: 13, weight: .semibold)).foregroundStyle(UI.text)
            Text(
                "The AI reads this with every message, in every chat of this project. Put here what you would otherwise paste again: the script, the rules of the piece, which models to use."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text).font(UI.font).foregroundStyle(UI.text).scrollContentBackground(.hidden)
                .padding(6).frame(height: 260)
                .background(RoundedRectangle(cornerRadius: 7).fill(UI.field))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.fieldBorder))
            HStack {
                Text("\(text.count) / \(ProjectNotes.maxLength)").font(UI.monoSmall)
                    .foregroundStyle(text.count > ProjectNotes.maxLength ? UI.danger : UI.faint)
                Spacer()
                Button("Done") {
                    save(); close()
                }
                .buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .popoverChrome(width: 440)
        .onDisappear { save() }
    }
}
