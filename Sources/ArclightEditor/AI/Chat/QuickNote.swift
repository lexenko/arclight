import AppKit
import SwiftUI

@Observable final class NotePresenter {
    @Observable final class Request: Identifiable {
        let id = UUID()
        let point: CGPoint
        let editing: Bool
        var clearSelection: (() -> Void)?
        let chat: ChatController
        var entries: [ChatController.Annotation]

        init(
            chat: ChatController, entries: [ChatController.Annotation], point: CGPoint = NSEvent.mouseLocation,
            editing: Bool = false
        ) {
            self.chat = chat
            self.entries = entries
            self.point = point
            self.editing = editing
        }
    }

    private(set) var request: Request?
    func begin(_ chat: ChatController, _ references: [String]) {
        guard !references.isEmpty else { return }
        dismiss()
        request = Request(chat: chat, entries: references.map { .init(reference: $0) })
    }

    func quote(_ chat: ChatController, _ excerpt: String, at point: CGPoint, clearSelection: (() -> Void)? = nil) {
        dismiss()
        request = Request(chat: chat, entries: [.init(reference: "“" + excerpt + "”", isExcerpt: true)], point: point)
        request?.clearSelection = clearSelection
    }

    func edit(_ chat: ChatController, _ entry: ChatController.Annotation) {
        dismiss()
        request = Request(chat: chat, entries: [entry], editing: true)
    }

    func dismiss(save: Bool? = nil) {
        guard let current = request else { return }
        request = nil
        current.clearSelection?()
        // Selecting text to copy should never add an attachment.
        if current.editing {
            guard save == true, let entry = current.entries.first,
                let index = current.chat.annotations.firstIndex(where: { $0.id == entry.id })
            else { return }
            current.chat.annotations[index] = entry
        } else if save ?? current.entries.contains(where: { !$0.isExcerpt && !$0.note.isEmpty }) {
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
                    let finish: (Bool) -> Void = { save in
                        guard presenter.request === request else { return }
                        presenter.dismiss(save: save)
                        if save { onAdded() }
                    }
                    Group {
                        if request.editing || request.entries.first?.isExcerpt == true {
                            CommentEditor(request: request, finish: finish)
                        } else {
                            QuickNoteEditor(request: request, finish: finish)
                        }
                    }.id(request.id)
                        .onReceive(NotificationCenter.default.publisher(for: .escapeInTextField)) { _ in finish(false) }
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

struct CommentEditor: View {
    @Bindable var request: NotePresenter.Request
    let finish: (Bool) -> Void
    @FocusState private var focused: Bool
    @State private var showContext = false

    var body: some View {
        let sound = request.entries[0].soundRequest
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: sound?.action.symbol ?? "quote.opening").foregroundStyle(UI.ai)
                Text(sound?.action.title ?? request.entries[0].reference).lineLimit(1).truncationMode(.middle)
                    .help(request.entries[0].reference)
                Spacer(minLength: 0)
                IconButton(symbol: "xmark", help: "Cancel (Esc)") { finish(false) }
            }.font(UI.small).foregroundStyle(UI.label2)
            if let sound {
                DisclosureButton(open: showContext, toggle: { showContext.toggle() }) {
                    Text("Timeline details").font(UI.small)
                    Spacer()
                    Text(sound.interval).font(UI.monoSmall)
                }.foregroundStyle(UI.label2)
                if showContext {
                    ScrollView {
                        Text(request.entries[0].reference).textSelection(.enabled)
                            .font(UI.monoSmall).foregroundStyle(UI.label2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 130)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(
                    "Add a comment…", text: $request.entries[0].note, axis: sound == nil ? .horizontal : .vertical
                )
                .lineLimit(sound == nil ? 1 : 10)
                .font(UI.font).textFieldStyle(.plain).foregroundStyle(UI.text)
                .focused($focused).onSubmit { finish(true) }.onExitCommand { finish(false) }
                .onKeyPress(keys: ["c"]) { key in
                    guard key.modifiers == .command, request.entries[0].note.isEmpty,
                        request.entries[0].isExcerpt
                    else { return .ignored }
                    ChatRow.copy(String(request.entries[0].reference.dropFirst().dropLast()))
                    finish(false)
                    return .handled
                }
                Button(request.editing ? "Save" : "Add") { finish(true) }
                    .buttonStyle(PillButtonStyle(primary: true, compact: true))
            }.padding(6).padding(.leading, 3)
                .background(UI.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? UI.ai.opacity(0.65) : UI.fieldBorder))
                .animation(Motion.animation(UI.fade), value: focused)
        }
        .padding(10).frame(width: sound == nil ? 310 : 378)
        .background(
            WindowObserver { window in
                guard let window, !focused else { return }
                focused = true
                if !(window.firstResponder is NSTextView) { window.selectNextKeyView(nil) }
            })
    }
}
