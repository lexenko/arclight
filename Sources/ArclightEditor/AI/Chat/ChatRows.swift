import AppKit
import ArclightCore
import SwiftUI

struct ChatRow: View, Equatable {
    let item: ChatItem
    var live = false
    var author = false
    var model: String?
    var turn: ChatTurn?
    var reply: ChatReply?
    var canGoBack = false
    var isEditing = false
    @Binding var editDraft: String
    var editFrom: () -> Void = {}
    var commitEdit: () -> Void = {}
    var cancelEdit: () -> Void = {}
    var revert: () -> Void = {}
    @State private var hover = false
    @State private var reviewExpanded = false
    @State private var showSoundContext = false
    @State private var editHeight: CGFloat = ChatTextView.minHeight
    @State private var editFocused = false
    @State private var revertPopover = false
    @State private var copyConfirming = false

    init(
        item: ChatItem, live: Bool = false, author: Bool = false, model: String? = nil, turn: ChatTurn? = nil,
        reply: ChatReply? = nil, canGoBack: Bool = false, isEditing: Bool = false,
        editDraft: Binding<String> = .constant(""),
        editFrom: @escaping () -> Void = {}, commitEdit: @escaping () -> Void = {},
        cancelEdit: @escaping () -> Void = {}, revert: @escaping () -> Void = {}
    ) {
        self.item = item
        self.live = live
        self.author = author
        self.model = model
        self.turn = turn
        self.reply = reply
        self.canGoBack = canGoBack
        self.isEditing = isEditing
        _editDraft = editDraft
        self.editFrom = editFrom
        self.commitEdit = commitEdit
        self.cancelEdit = cancelEdit
        self.revert = revert
    }

    static func == (a: ChatRow, b: ChatRow) -> Bool {
        a.item == b.item && a.live == b.live && a.canGoBack == b.canGoBack && a.author == b.author
            && a.model == b.model && a.turn == b.turn && a.reply == b.reply && a.isEditing == b.isEditing
            && (!a.isEditing || a.editDraft == b.editDraft)
    }

    var body: some View {
        switch item.kind {
        case .user: userColumn.environment(\.quoteChat, nil)
        case .assistant:
            ChatAssistantRow(
                text: item.text, live: live, author: item.created, showsAuthor: author,
                model: model, turn: turn
            )
            .contextMenu {
                if let reply { Button("Copy Reply") { Self.copy(reply.text) } }
            }
        case .thinking: ChatThinkingRow(item: item, live: live && item.duration == nil)
        case .tool: ChatToolRow(item: item)
        case .notice:
            if let hold = item.reviewHold {
                VStack(alignment: .leading, spacing: 6) {
                    Text(hold.message).foregroundStyle(UI.label2)
                    if !hold.feedback.isEmpty {
                        Button {
                            reviewExpanded.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: reviewExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                                Text("Review notes")
                            }
                            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityValue(reviewExpanded ? "Expanded" : "Collapsed")
                        if reviewExpanded {
                            Text(hold.feedback).textSelection(.enabled).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.font(UI.small).foregroundStyle(UI.label2).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(item.text).font(UI.small).foregroundStyle(UI.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
        case .choice, .approval: EmptyView()
        case .error:
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(UI.danger)
                Text(item.text).font(UI.small).foregroundStyle(UI.text).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var userColumn: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let files = item.attachments, !files.isEmpty { userAttachments(files) }
            if isEditing {
                editComposer
            } else {
                if !item.text.isEmpty { userBubble }
                userActions
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, isEditing ? 8 : 30)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    private func userAttachments(_ files: [ChatAttachment]) -> some View {
        FlowLayout(spacing: 6, alignment: .trailing) {
            ForEach(files) { a in
                if a.kind == .image {
                    AttachmentThumb(attachment: a, side: 72)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.border))
                        .help("\(a.name): click to open")
                        .cursor(.pointingHand)
                        .onClick { _ in NSWorkspace.shared.open(URL(fileURLWithPath: a.path)) }
                } else {
                    AttachmentChip(attachment: a)
                }
            }
        }
    }

    private var editComposer: some View {
        let canCommit =
            !editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(item.attachments ?? []).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            ChatTextView(
                text: $editDraft, height: $editHeight, focused: $editFocused,
                enabled: true, visible: true, label: "Edit previous chat message",
                submit: commitEdit,
                escape: {
                    cancelEdit()
                    return true
                },
                files: { _ in }, image: { _ in }
            )
            .frame(height: editHeight)
            Text(
                "Replaces later messages and restores existing scenes. Project settings, project audio, thumbnails and assets stay as they are."
            )
            .font(UI.small).foregroundStyle(UI.dim)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            HStack(spacing: 6) {
                Spacer(minLength: 4)
                Button("Cancel", action: cancelEdit)
                    .buttonStyle(HoverButtonStyle(name: "cancel inline edit", height: 28))
                Button("Save & Send", action: commitEdit)
                    .buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!canCommit)
            }
            .padding(.horizontal, 8).padding(.bottom, 7)
        }
        .padding(.top, 3)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(UI.field))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(editFocused ? UI.accent.opacity(0.6) : UI.fieldBorder, lineWidth: 1)
        )
    }

    private var userBubble: some View {
        let request = SoundTimelinePrompt.messageWithoutContext(item.text)
        return VStack(alignment: .leading, spacing: 6) {
            CommentText(value: CommentText.plain(showSoundContext ? item.text : (request ?? item.text)))
                .fixedSize(horizontal: false, vertical: true)
            if request != nil {
                Button {
                    showSoundContext.toggle()
                } label: {
                    Label("Timeline details", systemImage: showSoundContext ? "chevron.down" : "chevron.right")
                        .font(UI.small).foregroundStyle(UI.label2).frame(minHeight: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityValue(showSoundContext ? "Expanded" : "Collapsed")
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(UI.border, lineWidth: 1))
        .contextMenu {
            Button("Copy Message") { Self.copy(item.text) }
            if canGoBack {
                Button("Edit Message", action: editFrom)
                Button("Restore Earlier Scenes…") { revertPopover.toggle() }
            }
        }
    }

    private var userActions: some View {
        let controlsShown = hover || revertPopover || copyConfirming
        return HStack(spacing: 2) {
            if let d = item.created {
                Text(d.formatted(date: .omitted, time: .shortened)).font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(UI.faint).padding(.trailing, 4)
            }
            CopyIconButton(help: "Copy message", onCopiedChange: { copyConfirming = $0 }) {
                Self.copy(item.text)
            }
            if canGoBack {
                IconButton(symbol: "pencil", help: "Edit message, replace later chat and restore existing scenes") {
                    editFrom()
                }
                IconButton(
                    symbol: "arrow.uturn.backward",
                    help: "Restore existing scenes to before this message",
                    active: revertPopover
                ) { revertPopover.toggle() }
                .fastPopover(isPresented: $revertPopover, edge: .top, align: .trailing) { revertPopoverContent }
            }
        }
        .frame(height: 22)
        .opacity(controlsShown ? 1 : 0)
        .animation(UI.fade, value: controlsShown)
        .allowsHitTesting(controlsShown)
    }

    private var revertPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Restore scenes to before this message?")
                .font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
            Text(
                "Restores existing scenes across all later messages. Manual edits block the restore. Chat, project settings, project audio, thumbnails and assets stay as they are."
            )
            .font(UI.small).foregroundStyle(UI.dim)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Spacer()
                Button("Cancel") { revertPopover = false }
                    .buttonStyle(HoverButtonStyle(name: "cancel revert", height: 28))
                Button("Restore") {
                    revertPopover = false
                    revert()
                }
                .buttonStyle(PillButtonStyle(primary: true))
            }
        }
        .popoverChrome(width: 260)
    }

    static func copy(_ s: String) { NSPasteboard.general.copyText(s) }

    static func markdown(_ s: String, remember: Bool = true) -> AttributedString {
        markdownCache.value(for: s, remember: remember) {
            (try? AttributedString(
                markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        }
    }

    static func liveMarkdown(_ s: String) -> AttributedString {
        guard let nl = s.lastIndex(of: "\n") else { return markdown(s, remember: false) }
        return markdown(String(s[...nl])) + markdown(String(s[s.index(after: nl)...]), remember: false)
    }

    private static let markdownCache = ChatContentCache<String, AttributedString>(limit: 4000)
}
