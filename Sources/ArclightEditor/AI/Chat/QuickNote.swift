import AppKit
import SwiftUI

@Observable final class NotePresenter {
    @Observable final class Request: Identifiable {
        let id = UUID()
        let point = NSEvent.mouseLocation
        let chat: ChatController
        var entries: [ChatController.Annotation]

        init(chat: ChatController, references: [String]) {
            self.chat = chat
            entries = references.map { .init(reference: $0) }
        }
    }

    private(set) var request: Request?
    func begin(_ chat: ChatController, _ references: [String]) {
        guard !references.isEmpty else { return }
        dismiss()
        request = Request(chat: chat, references: references)
    }

    func dismiss(save: Bool? = nil) {
        guard let current = request else { return }
        request = nil
        // Keep work on click-away, but don't collect empty notes by accident.
        if save ?? current.entries.contains(where: { !$0.note.isEmpty }) {
            withMotion(Motion.snappy) { current.chat.annotations += current.entries }
        }
    }
}

extension EnvironmentValues {
    @Entry var notePresenter: NotePresenter? = nil
}

struct QuickNoteHost: ViewModifier {
    let presenter: NotePresenter
    var onAdded: () -> Void = {}

    func body(content: Content) -> some View {
        let request = presenter.request
        content.environment(\.notePresenter, presenter)
            .fastPopover(
                isPresented: Binding(
                    get: { presenter.request != nil },
                    set: { visible in
                        if !visible && presenter.request?.id == request?.id { presenter.dismiss() }
                    }), align: .center, gap: 10, cursor: request?.point
            ) {
                if let request {
                    QuickNoteEditor(request: request) { save in
                        if presenter.request === request { presenter.dismiss(save: save); if save { onAdded() } }
                    }.id(request.id)
                }
            }
    }
}

struct QuickNoteEditor: View {
    @Bindable var request: NotePresenter.Request
    let finish: (Bool) -> Void
    @FocusState private var focus: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Note for AI Chat", systemImage: "text.bubble.fill")
                .font(UI.font.weight(.semibold)).foregroundStyle(UI.ai)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($request.entries) { $entry in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(entry.reference).font(UI.small).foregroundStyle(UI.label2)
                                    .lineLimit(1).truncationMode(.middle).help(entry.reference)
                                TextField("What would you like to change?", text: $entry.note)
                                    .textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text)
                                    .focused($focus, equals: entry.id)
                                    .onSubmit {
                                        if let i = request.entries.firstIndex(where: { $0.id == entry.id }),
                                            i + 1 < request.entries.count
                                        {
                                            focus = request.entries[i + 1].id
                                        } else {
                                            finish(true)
                                        }
                                    }
                                    .onExitCommand { finish(false) }
                                    .padding(.horizontal, 9).frame(height: 32)
                                    .background(UI.bg, in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6).strokeBorder(
                                            focus == entry.id ? UI.ai : UI.border))
                            }.frame(height: 56).id(entry.id)
                        }
                    }
                }.frame(height: CGFloat(min(3, request.entries.count) * 64 - 8))
                    .onChange(of: focus) { _, id in
                        if let id { withMotion(Motion.snappy) { reader.scrollTo(id) } }
                    }
            }
            HStack {
                Spacer()
                Button("Cancel") { finish(false) }.buttonStyle(PillButtonStyle(compact: true)).keyboardShortcut(
                    .cancelAction)
                Button("Add to draft") { finish(true) }.buttonStyle(PillButtonStyle(primary: true, compact: true))
            }
        }.popoverChrome(width: 328)
            .background(
                WindowObserver { window in
                    guard let window, focus == nil else { return }
                    focus = request.entries.first?.id
                    if !(window.firstResponder is NSTextView) { window.selectNextKeyView(nil) }
                })
    }
}
