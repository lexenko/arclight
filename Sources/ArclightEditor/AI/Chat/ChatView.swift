import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

/// The AI panel's Chat tab: talk to the AI in the editor, no outside agent needed. Its changes land in the
/// Activity tab like any agent's, with revert.
struct ChatView: View {
    /// Not observed: only choice cards read it (and they observe it themselves). Observing it here redrew the
    /// whole chat on every document change.
    let doc: EditorDocument
    let chat: ChatController
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 0) {
            ChatProgress(chat: chat).animation(UI.fade, value: chat.transcript.plan == nil && chat.activity == nil)
            if chat.transcript.items.isEmpty {
                ChatEmptyState(chat: chat).frame(maxHeight: .infinity, alignment: .top)
            } else {
                // Equatable: typing in the field (draft) or attaching files doesn't redraw the history.
                ChatMessageList(
                    doc: doc, chat: chat, items: chat.transcript.items, running: chat.running,
                    activity: chat.activity, liveSpeed: chat.liveTokensPerSecond, revision: chat.revision,
                    turns: chat.transcript.turns
                )
                .equatable()
            }
            ChatInput(chat: chat)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
            guard chat.hasCredentials else { return false }
            Self.load(providers) { urls, images in
                chat.attach(files: urls)
                for d in images { chat.attach(image: d) }
            }
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 8).stroke(UI.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .background(RoundedRectangle(cornerRadius: 8).fill(UI.accent.opacity(0.06)))
                    .overlay(
                        Label("Drop to attach", systemImage: "paperclip").font(UI.small).foregroundStyle(UI.accent)
                    )
                    .padding(4).allowsHitTesting(false)
            }
        }
        // A key saved or the backend switched in Settings: redraw (status line, empty state, field).
        .onReceive(NotificationCenter.default.publisher(for: ChatSettingsChange.name)) { _ in chat.settingsChanged() }
    }

    static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: d)
    }

    /// Files and images dropped on the chat: file URLs, else image data as PNG.
    static func load(_ providers: [NSItemProvider], done: @escaping ([URL], [Data]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        var images: [Data] = []
        for p in providers {
            group.enter()
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    if let u { lock.withLock { urls.append(u) } }
                    group.leave()
                }
            } else {
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in
                    if let d, let rep = NSBitmapImageRep(data: d),
                        let png = rep.representation(using: .png, properties: [:])
                    {
                        lock.withLock { images.append(png) }
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { done(urls, images) }
    }
}

/// The message list. Lazy: only rows on screen are laid out, so a long chat stays fast while it streams.
private struct ChatMessageList: View, Equatable {
    let doc: EditorDocument
    let chat: ChatController
    let items: [ChatItem]
    let running: Bool
    let activity: String?
    let liveSpeed: Double?
    let revision: Int
    let turns: [ChatTurn]
    /// The list is scrolled to (near) the bottom: new rows keep it there. Scrolling up stops following.
    @State private var pinned = true
    @State private var scrollCtrl = ChatScrollController()
    @State private var jumpHover = false
    @State private var editingItemID: String?
    @State private var editDraft = ""

    private var liveSpeedInt: Int? { running ? liveSpeed.map { Int($0.rounded()) } : nil }

    static func == (a: Self, b: Self) -> Bool {
        // `revision` moves with every change to the rows: comparing the rows themselves (megabytes of text and
        // pictures, 30 times a second) would cost more than the redraw it saves.
        a.revision == b.revision && a.running == b.running && a.activity == b.activity
            && a.liveSpeedInt == b.liveSpeedInt
            && a.items.count == b.items.count && a.chat === b.chat && a.turns.count == b.turns.count
    }

    var body: some View {
        let lastId = items.last?.id
        let lines = ChatLine.lines(items, turns: turns, running: running)
        ScrollView {
            // VStack (not LazyVStack): variable-height Markdown/choice/tool rows make macOS LazyVStack
            // re-estimate offscreen row heights as you scroll down, causing the viewport to jump back up.
            VStack(alignment: .leading, spacing: 16) {
                ForEach(lines) { line in
                    VStack(alignment: .leading, spacing: 8) {
                        if let d = line.day { ChatDayDivider(title: d) }
                        switch line.block {
                        case .item(let item):
                            if item.kind == .choice, let c = item.choice {
                                ChoiceCard(doc: doc, chat: chat, choice: c)
                            } else if item.kind == .approval, let a = item.approval {
                                ApprovalCard(
                                    chat: chat, approval: a, resolved: item.ok != nil, allowed: item.ok == true)
                            } else {
                                ChatRow(
                                    item: item, live: running && item.id == lastId, author: line.author,
                                    model: line.model,
                                    turn: item.kind == .assistant ? line.turn : nil,
                                    canGoBack: !running && item.checkpoint != nil,
                                    isEditing: !running && editingItemID == item.id,
                                    editDraft: $editDraft,
                                    editFrom: {
                                        editDraft = item.text
                                        editingItemID = item.id
                                    },
                                    commitEdit: {
                                        let nextText = editDraft
                                        editingItemID = nil
                                        chat.commitInlineEdit(item, newText: nextText)
                                    },
                                    cancelEdit: {
                                        editingItemID = nil
                                    },
                                    revert: { chat.revertTurn(item) }
                                )
                                .equatable()
                            }
                        case .work(let steps):
                            ChatWorkGroup(
                                steps: steps, live: running && steps.last?.id == lastId, liveSpeed: liveSpeed
                            )
                            .equatable()
                        }
                        // A reply draws its turn's line itself, next to its copy button.
                        if let t = line.turn, !line.isReply { HoverTurnFooter(turn: t) }
                    }
                }
                // Before the first event of a turn arrives, something must show that it started.
                if running, case .item(let last)? = lines.last?.block, last.kind != .assistant {
                    ChatWorking(label: activity, liveSpeed: liveSpeed)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            // Wide panels (expanded) keep a readable line length.
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(
                ChatScrollObserver(controller: scrollCtrl) { atBottom in
                    if pinned != atBottom { pinned = atBottom }
                })
        }
        .onChange(of: revision) { _, _ in
            if pinned, !scrollCtrl.isLiveScrolling {
                DispatchQueue.main.async {
                    if pinned, !scrollCtrl.isLiveScrolling { scrollCtrl.scrollToBottom(animated: false) }
                }
            }
        }
        .onChange(of: items.last?.id) { _, _ in
            // New user message (or committed inline edit) always brings the list back down.
            if items.last?.kind == .user {
                pinned = true
                DispatchQueue.main.async { scrollCtrl.scrollToBottom(animated: false) }
            }
        }
        .onChange(of: running) { _, now in
            if now { editingItemID = nil }
        }
        .onAppear {
            DispatchQueue.main.async { scrollCtrl.scrollToBottom(animated: false) }
        }
        .overlay(alignment: .bottom) {
            if !pinned {
                Button {
                    pinned = true
                    scrollCtrl.scrollToBottom(animated: true)
                } label: {
                    HStack(spacing: 5) {
                        if running {
                            ProgressView().controlSize(.mini)
                            Text("AI is writing").font(UI.small)
                        }
                        Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(jumpHover ? UI.text : UI.label2)
                    .padding(.horizontal, running ? 10 : 0)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(Capsule().fill(jumpHover ? UI.hover : UI.raised))
                    .overlay(Capsule().stroke(UI.border))
                    .shadow(color: .black.opacity(0.22), radius: 6, y: 2)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).cursor(.pointingHand).onHover { jumpHover = $0 }
                .help("Jump to the latest (⌘↓)")
                .keyboardShortcut(.downArrow, modifiers: .command)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private static let bottom = "chat-bottom"
}

/// One chat row: the user's message, the AI's reply (Markdown), its thinking (folded), a tool call, a notice.
struct ChatRow: View, Equatable {
    let item: ChatItem
    /// The row the running turn is writing to now.
    var live = false
    /// A reply that starts the turn's answer: "✦ Arclight · 14:32" above it.
    var author = false
    /// Model id or short label for the assistant turn.
    var model: String?
    /// The turn this reply ends: its time, tokens and cost, drawn under it.
    var turn: ChatTurn?
    /// User rows: the message can be gone back to (it has a checkpoint and nothing is running).
    var canGoBack = false
    var isEditing = false
    @Binding var editDraft: String
    var editFrom: () -> Void = {}
    var commitEdit: () -> Void = {}
    var cancelEdit: () -> Void = {}
    var revert: () -> Void = {}
    @State private var hover = false
    @State private var editHeight: CGFloat = ChatTextView.minHeight
    @State private var editFocused = false
    @State private var revertPopover = PopoverToggle()
    @State private var copyConfirming = false

    init(
        item: ChatItem, live: Bool = false, author: Bool = false, model: String? = nil, turn: ChatTurn? = nil,
        canGoBack: Bool = false, isEditing: Bool = false, editDraft: Binding<String> = .constant(""),
        editFrom: @escaping () -> Void = {}, commitEdit: @escaping () -> Void = {},
        cancelEdit: @escaping () -> Void = {}, revert: @escaping () -> Void = {}
    ) {
        self.item = item
        self.live = live
        self.author = author
        self.model = model
        self.turn = turn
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
            && a.model == b.model && a.turn == b.turn && a.isEditing == b.isEditing
            && (!a.isEditing || a.editDraft == b.editDraft)
    }

    var body: some View {
        switch item.kind {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                if let files = item.attachments, !files.isEmpty {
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
                if isEditing {
                    let canCommit =
                        !editDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || !(item.attachments ?? []).isEmpty
                    VStack(alignment: .leading, spacing: 6) {
                        ChatTextView(
                            text: $editDraft, height: $editHeight, focused: $editFocused,
                            enabled: true, visible: true,
                            submit: commitEdit,
                            escape: { cancelEdit(); return true },
                            files: { _ in }, image: { _ in }
                        )
                        .frame(height: editHeight)
                        HStack(spacing: 6) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.uturn.backward").font(.system(size: 9))
                                Text("Reverts later messages & scenes")
                            }
                            .font(.system(size: 10)).foregroundStyle(UI.faint).lineLimit(1)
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
                } else {
                    if !item.text.isEmpty {
                        Text(item.text).font(Self.body).foregroundStyle(UI.text).textSelection(.enabled)
                            .lineSpacing(3.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 13).padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(UI.raised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(UI.border, lineWidth: 1)
                            )
                            .contextMenu {
                                Button("Copy Message") { Self.copy(item.text) }
                                if canGoBack {
                                    Button("Edit Message", action: editFrom)
                                    Button("Revert This Turn…") { revertPopover.toggle() }
                                }
                            }
                    }
                    // Shown on hover, like the reply's copy button: the row keeps its height either way.
                    let controlsShown = hover || revertPopover.isPresented || copyConfirming
                    HStack(spacing: 2) {
                        if let d = item.created {
                            Text(d.formatted(date: .omitted, time: .shortened)).font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(UI.faint).padding(.trailing, 4)
                        }
                        CopyIconButton(help: "Copy message", onCopiedChange: { copyConfirming = $0 }) {
                            Self.copy(item.text)
                        }
                        if canGoBack {
                            IconButton(
                                symbol: "pencil",
                                help: "Edit message inline (reverts later scenes & messages)"
                            ) { editFrom() }
                            IconButton(
                                symbol: "arrow.uturn.backward",
                                help: "Revert this turn: put scenes back to how they were before it",
                                active: revertPopover.isPresented
                            ) { revertPopover.toggle() }
                            .fastPopover(isPresented: $revertPopover.presented, edge: .top, align: .trailing) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Revert scenes to before this message?")
                                        .font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                                    Text("The conversation stays, and changes remain in each scene's History.")
                                        .font(UI.small).foregroundStyle(UI.dim)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 6) {
                                        Spacer()
                                        Button("Cancel") { revertPopover.dismiss() }
                                            .buttonStyle(HoverButtonStyle(name: "cancel revert", height: 28))
                                        Button("Revert") { revertPopover.dismiss(); revert() }
                                            .buttonStyle(PillButtonStyle(primary: true))
                                    }
                                }
                                .popoverChrome(width: 260)
                            }
                        }
                    }
                    .frame(height: 22)
                    .opacity(controlsShown ? 1 : 0)
                    .animation(UI.fade, value: controlsShown)
                    .allowsHitTesting(controlsShown)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, isEditing ? 8 : 30)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
        case .assistant:
            ChatAssistantRow(
                text: item.text, live: live, author: author ? item.created : nil, showsAuthor: author,
                model: model, turn: turn)
        case .thinking:
            ChatThinkingRow(item: item, live: live && item.duration == nil)
        case .tool:
            ChatToolRow(item: item)
        case .notice:
            Text(item.text).font(UI.small).foregroundStyle(UI.dim).frame(maxWidth: .infinity, alignment: .leading)
        case .choice:
            EmptyView()  // drawn by ChoiceCard (it needs the document and the chat)
        case .approval:
            EmptyView()  // drawn by ApprovalCard
        case .error:
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(UI.danger)
                Text(item.text).font(UI.small).foregroundStyle(UI.text).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Message text: a touch larger than the editor's UI font, for reading.
    static let body = Font.system(size: 13)

    static func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    /// Inline Markdown of one block, remembered unless `remember` is off (the block a reply is writing).
    static func markdown(_ s: String, remember: Bool = true) -> AttributedString {
        if let hit = markdownCache.object(forKey: s as NSString) { return hit.value }
        let a =
            (try? AttributedString(
                markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        if remember { markdownCache.setObject(Boxed(a), forKey: s as NSString) }
        return a
    }

    /// The block a reply is writing changes every frame: its finished lines are parsed once, only its last line
    /// again, and that one isn't remembered.
    static func liveMarkdown(_ s: String) -> AttributedString {
        guard let nl = s.lastIndex(of: "\n") else { return markdown(s, remember: false) }
        return markdown(String(s[...nl])) + markdown(String(s[s.index(after: nl)...]), remember: false)
    }

    private static let markdownCache: NSCache<NSString, Boxed<AttributedString>> = {
        let c = NSCache<NSString, Boxed<AttributedString>>()
        c.countLimit = 4000
        return c
    }()
}

/// A tool call: friendly summary + argument subtitle, duration, inline preview image when present, click for details.
struct ChatToolRow: View {
    let item: ChatItem
    @State private var open = false

    var body: some View {
        let img = ChatImageCache.image(item)
        let detail = ChatToolNames.detail(tool: item.tool ?? "", input: item.input)
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withMotion(Motion.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    status.frame(width: 12)
                    Text(item.ok == nil ? ChatToolNames.doing(item.tool ?? "") : ChatToolNames.done(item.tool ?? ""))
                        .font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                    if let detail {
                        Text(detail).font(UI.small).foregroundStyle(UI.dim).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if let d = item.duration, d >= 0.1 {
                        Text(d < 10 ? String(format: "%.1fs", d) : "\(Int(d.rounded()))s")
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(UI.faint)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(UI.faint).rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 8).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(UI.raised))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).help(open ? "Hide tool details" : "Show tool details")
            if let img, !open {
                Button {
                    withMotion(Motion.snappy) { open = true }
                } label: {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(maxHeight: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(UI.border, lineWidth: 1))
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Preview from tool — click to expand details")
                .padding(.leading, 4)
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if let tool = item.tool, !tool.isEmpty {
                        Text(tool).font(UI.monoSmall).foregroundStyle(UI.faint)
                    }
                    if let input = item.input, !input.isEmpty, input != "{}" {
                        Text(input.count > 600 ? String(input.prefix(600)) + "…" : input).font(UI.monoSmall)
                            .foregroundStyle(UI.faint).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !item.text.isEmpty {
                        Text(item.text).font(UI.monoSmall).foregroundStyle(UI.label2).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let img {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(UI.border, lineWidth: 1))
                    }
                }
                .padding(.leading, 18).transition(.opacity)
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch item.ok {
        case nil: ProgressView().controlSize(.mini)
        case true?: Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.success)
        case false?: Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.danger)
        }
    }
}

/// Shown under the last row while a turn runs.
private struct ChatWorking: View {
    var label: String?
    var liveSpeed: Double? = nil
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text((label ?? "Working") + "…").font(UI.small).foregroundStyle(UI.dim).shimmering()
            if let liveSpeed {
                Text("· \(ChatTurnFooter.speed(liveSpeed))")
                    .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(UI.faint)
            }
        }
    }
}

/// No messages yet: how to start, or what's missing.
private struct ChatEmptyState: View {
    let chat: ChatController
    static let examples = [
        "Make a 5-second title card that says “Launch day”.",
        "Make the selected text bigger and slow down its reveal.",
        "Make a YouTube thumbnail for this episode with two A/B variants.",
    ]

    var body: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(UI.raised)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(UI.border, lineWidth: 1))
                .overlay(
                    Image(systemName: "sparkles").font(.system(size: 18, weight: .medium)).foregroundStyle(UI.ai)
                )
                .frame(width: 44, height: 44)
            VStack(spacing: 6) {
                Text("Start a conversation").font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
                Text(
                    chat.hasCredentials
                        ? "Ask for a scene, a thumbnail or a change. Every edit shows live and can be undone in Activity."
                        : "To chat here, add an API key or select Hermes Agent in Settings."
                )
                .font(UI.small).foregroundStyle(UI.dim).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 300)
            }
            if chat.kind == .cli, CLILocator.locate(custom: ChatSettings.cliPath) == nil {
                Label(
                    "Claude CLI wasn't found. Set its path in Settings ▸ AI, or switch connection there.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            } else if chat.kind == .hermes, CLILocator.locateHermes(custom: ChatSettings.hermesPath) == nil {
                Label(
                    "Hermes CLI wasn't found. Set its path in Settings ▸ AI, or switch connection there.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
            }
            if chat.hasCredentials {
                VStack(spacing: 7) {
                    ForEach(Array(Self.examples.enumerated()), id: \.offset) { i, s in
                        EmptyPromptCard(symbol: Self.icons[i], prompt: s) { chat.insert(s) }
                    }
                }
                .frame(maxWidth: 360)
            } else {
                Button("Open AI settings") { ChatSettingsLink.open() }.buttonStyle(PillButtonStyle(primary: true))
                    .cursor(.pointingHand)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static let icons = ["textformat.size", "slider.horizontal.3", "photo.on.rectangle.angled"]
}

private struct EmptyPromptCard: View {
    let symbol: String
    let prompt: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(UI.ai).frame(width: 18)
                Text(prompt).font(UI.small).foregroundStyle(hover ? UI.text : UI.label2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.left").font(.system(size: 9, weight: .bold))
                    .foregroundStyle(hover ? UI.label2 : UI.faint)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hover ? UI.hover : UI.raised.opacity(0.75)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(UI.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

enum ChatSettingsLink {
    static func open() { (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI") }
}

/// The model's thinking. Starts expanded while live (and can be collapsed anytime), then folds to "Thought for Ns".
struct ChatThinkingRow: View {
    let item: ChatItem
    let live: Bool
    @State private var userOpen: Bool?
    @State private var pulse = false

    private var isOpen: Bool { userOpen ?? live }

    var body: some View {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withMotion(Motion.snappy) { userOpen = !isOpen }
            } label: {
                HStack(spacing: 4) {
                    if !text.isEmpty {
                        Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    Image(systemName: "brain").font(.system(size: 9))
                    Text(label).font(UI.small)
                }
                .foregroundStyle(UI.dim).opacity(live && pulse ? 0.45 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(text.isEmpty ? .arrow : .pointingHand)
            .disabled(text.isEmpty)
            .helpIfPresent(text.isEmpty ? "" : isOpen ? "Collapse thinking" : "Expand thinking")
            if isOpen, !text.isEmpty {
                if live {
                    ChatThinkingTail(text: text).padding(.leading, 13)
                } else {
                    Text(text).font(UI.small).foregroundStyle(UI.dim).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 13).transition(.opacity)
                }
            }
        }
        .onAppear {
            guard live, !Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onChange(of: live) { was, now in
            if !now {
                withAnimation(nil) { pulse = false }
                if was { withMotion(Motion.snappy) { userOpen = nil } }
            }
        }
    }

    private var label: String {
        if live { return "Thinking…" }
        guard let d = item.duration else { return "Thought" }
        return d < 1 ? "Thought briefly" : "Thought for \(Int(d.rounded()))s"
    }
}

/// The newest lines of thinking as they come, fading out at the top.
struct ChatThinkingTail: View {
    let text: String
    var body: some View {
        Text(String(text.suffix(700))).font(UI.small).foregroundStyle(UI.faint)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: 64, alignment: .bottomLeading).clipped()
            .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
    }
}

/// Custom Arclight thread switcher in the unified AI bar: shows status dots, relative dates, message counts,
/// inline rename & delete, and search filter — no nested NSMenu submenus.
struct ChatThreadButton: View {
    let doc: EditorDocument
    let chats: ChatStore
    @State private var popover = PopoverToggle()
    @State private var filter = ""
    @State private var renaming: String?
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private var title: String {
        chats.list.first { $0.id == chats.activeID }?.title ?? "New chat"
    }

    private var filtered: [ChatTranscript.Summary] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return chats.list }
        return chats.list.filter { $0.title.lowercased().contains(q) }
    }

    var body: some View {
        HeaderChip(active: popover.isPresented, action: { popover.toggle() }) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(UI.dim)
                if chats.runningCount > (chats.status(chats.activeID) == .running ? 1 : 0) {
                    Circle().fill(UI.ai).frame(width: 5.5, height: 5.5).help("Another chat is working")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minWidth: 48, maxWidth: .infinity, alignment: .leading)
        .layoutPriority(-1)
        .help("Threads (\(chats.list.count)) · ⌘K")
        .onReceive(NotificationCenter.default.publisher(for: .toggleChatSwitcher)) { n in
            if (n.object as? EditorDocument) === doc { popover.toggle() }
        }
        .fastPopover(isPresented: $popover.presented, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    SmallCapsLabel("Threads")
                    Spacer()
                    Button {
                        chats.newChat()
                        popover.dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                            Text("New chat").font(UI.small)
                            Text("⌘N").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(UI.faint)
                        }
                    }
                    .buttonStyle(HoverButtonStyle(name: "new chat", height: 22))
                }
                if chats.list.count > 5 {
                    ThemedTextField(placeholder: "Filter threads…", text: $filter)
                }
                let rows = Array(filtered.prefix(40))
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { c in
                            ChatThreadRow(
                                summary: c,
                                front: c.id == chats.activeID,
                                status: chats.status(c.id),
                                renaming: renaming == c.id,
                                name: $name,
                                nameFocused: $nameFocused,
                                openRow: {
                                    chats.select(c.id)
                                    popover.dismiss()
                                },
                                startRename: {
                                    name = c.title
                                    renaming = c.id
                                    DispatchQueue.main.async { nameFocused = true }
                                },
                                commitRename: {
                                    chats.rename(c.id, to: name)
                                    renaming = nil
                                },
                                deleteRow: {
                                    chats.delete(c.id)
                                }
                            )
                        }
                        if rows.isEmpty {
                            Text("No matching threads.").font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 12)
                        }
                    }
                }
                .frame(height: min(max(44, CGFloat(rows.count) * 46), 310))
            }
            .popoverChrome(width: 320)
            .onDisappear {
                filter = ""
                renaming = nil
            }
        }
    }
}

private struct ChatThreadRow: View {
    let summary: ChatTranscript.Summary
    let front: Bool
    let status: ChatController.Status
    let renaming: Bool
    @Binding var name: String
    var nameFocused: FocusState<Bool>.Binding
    let openRow: () -> Void
    let startRename: () -> Void
    let commitRename: () -> Void
    let deleteRow: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            dot.frame(width: 8)
            VStack(alignment: .leading, spacing: 1) {
                if renaming {
                    TextField("Name", text: $name)
                        .textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text)
                        .focused(nameFocused)
                        .onSubmit(commitRename)
                } else {
                    Text(summary.title).font(UI.font.weight(front ? .semibold : .regular))
                        .foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
                }
                Text(caption).font(.system(size: 10.5)).foregroundStyle(status == .failed ? UI.danger : UI.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if hover && !renaming {
                HStack(spacing: 2) {
                    IconButton(symbol: "pencil", help: "Rename thread", action: startRename)
                    IconButton(symbol: "trash", help: "Delete thread", action: deleteRow)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(front ? UI.selected : hover ? UI.hover : .clear))
        .contentShape(Rectangle())
        .cursor(.pointingHand)
        .onTapGesture { if !renaming { openRow() } }
        .onHover { hover = $0 }
    }

    private var caption: String {
        switch status {
        case .running: return "Working…"
        case .waiting: return "Waiting for your answer"
        case .failed: return "Stopped on an error"
        case .idle:
            return "\(ChatView.date(summary.date)) · \(summary.messages) message\(summary.messages == 1 ? "" : "s")"
        }
    }

    @ViewBuilder private var dot: some View {
        switch status {
        case .running: StatusDot(color: UI.ai, pulsing: true)
        case .waiting: StatusDot(color: UI.warning)
        case .failed: StatusDot(color: UI.danger)
        case .idle: StatusDot(color: front ? UI.accent : UI.faint.opacity(0.4), size: 5)
        }
    }
}

final class Boxed<T> {
    let value: T
    init(_ v: T) { value = v }
}

/// Pictures tools returned, decoded once per row instead of on every redraw.
enum ChatImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 60
        return c
    }()

    static func image(_ item: ChatItem) -> NSImage? {
        guard let d = item.image else { return nil }
        if let hit = cache.object(forKey: item.id as NSString) { return hit }
        guard let img = NSImage(data: d) else { return nil }
        cache.setObject(img, forKey: item.id as NSString)
        return img
    }
}

/// The header's Notes button: what every chat of this project should know (`ProjectNotes`).
struct ProjectNotesButton: View {
    let project: URL
    @State private var popover = PopoverToggle()
    @State private var text = ""
    @State private var has = false

    var body: some View {
        IconButton(
            symbol: has ? "note.text" : "note.text.badge.plus",
            help: "Project notes: the script, rules, models to use — sent to the AI with every message, in every chat",
            active: has || popover.isPresented
        ) {
            text = ProjectNotes.read(project) ?? ""
            popover.toggle()
        }
        .onAppear { has = ProjectNotes.read(project) != nil }
        .fastPopover(isPresented: $popover.presented, edge: .bottom, align: .trailing) {
            ProjectNotesEditor(project: project, text: $text) { popover.dismiss() }
                .onDisappear {
                    try? ProjectNotes.write(text, project: project)
                    has = ProjectNotes.read(project) != nil
                }
        }
    }
}

/// Shared custom-themed project notes editor popover content.
struct ProjectNotesEditor: View {
    let project: URL
    @Binding var text: String
    let close: () -> Void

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
                Button("Done", action: close).buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .popoverChrome(width: 440)
    }
}

/// A band of light passing over a label while the thing it names is happening.
private struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        if Motion.reduce {
            content
        } else {
            content
                .overlay {
                    GeometryReader { g in
                        LinearGradient(
                            colors: [.clear, UI.text.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: 56)
                        .offset(x: phase * (g.size.width + 56) - 56)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { phase = 1 }
                }
        }
    }
}

extension View {
    func shimmering(_ on: Bool = true) -> some View { modifier(ShimmerIf(on: on)) }
}

private struct ShimmerIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.modifier(Shimmer()) } else { content }
    }
}

/// Coordinates native AppKit `NSScrollView` bounds and live-scroll state so scrolling never glitches on rubber-band
/// overscroll and programmatic auto-scroll never fights user scroll gestures.
final class ChatScrollController {
    weak var scrollView: NSScrollView?
    private(set) var isLiveScrolling = false

    func updateLiveScrolling(_ live: Bool) {
        isLiveScrolling = live
    }

    func scrollToBottom(animated: Bool) {
        guard !isLiveScrolling, let sv = scrollView, let doc = sv.documentView else { return }
        let docH = doc.frame.height
        let visH = sv.contentView.bounds.height
        let insets = sv.contentInsets
        let targetY: CGFloat =
            doc.isFlipped
            ? max(-insets.top, docH + insets.bottom - visH)
            : -insets.bottom
        let pt = NSPoint(x: 0, y: targetY)
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                sv.contentView.animator().setBoundsOrigin(pt)
            }
            sv.reflectScrolledClipView(sv.contentView)
        } else {
            sv.contentView.setBoundsOrigin(pt)
            sv.reflectScrolledClipView(sv.contentView)
        }
    }
}

/// Observes the enclosing `NSScrollView` natively via AppKit notifications: keeps pinned to bottom when document height
/// grows passively (instead of falsely tripping `"AI is writing"` while at the bottom) and clamps elastic overscroll.
private struct ChatScrollObserver: NSViewRepresentable {
    let controller: ChatScrollController
    let onAtBottomChanged: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let v = ObserverView()
        v.controller = controller
        v.onAtBottomChanged = onAtBottomChanged
        return v
    }

    func updateNSView(_ v: ObserverView, context: Context) {
        v.controller = controller
        v.onAtBottomChanged = onAtBottomChanged
    }

    final class ObserverView: NSView {
        weak var controller: ChatScrollController?
        var onAtBottomChanged: (Bool) -> Void = { _ in }
        private var tokens: [NSObjectProtocol] = []
        private var lastAtBottom = true
        private var lastDocHeight: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            detach()
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            controller?.scrollView = sv
            lastDocHeight = doc.frame.height
            let clip = sv.contentView
            clip.postsBoundsChangedNotifications = true
            doc.postsFrameChangedNotifications = true
            let nc = NotificationCenter.default
            tokens.append(
                nc.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: sv, queue: .main) {
                    [weak self] _ in
                    self?.controller?.updateLiveScrolling(true)
                })
            tokens.append(
                nc.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: sv, queue: .main) {
                    [weak self] _ in
                    self?.controller?.updateLiveScrolling(false)
                    self?.evaluatePosition(fromScroll: true)
                })
            tokens.append(
                nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) {
                    [weak self] _ in
                    self?.evaluatePosition(fromScroll: true)
                })
            tokens.append(
                nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: .main) {
                    [weak self] _ in
                    self?.handleDocResize()
                })
        }

        private func handleDocResize() {
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            let docH = doc.frame.height
            let grew = abs(docH - lastDocHeight) > 0.5
            lastDocHeight = docH
            if grew, lastAtBottom, !(controller?.isLiveScrolling ?? false) {
                controller?.scrollToBottom(animated: false)
                return
            }
            evaluatePosition(fromScroll: false)
        }

        private func evaluatePosition(fromScroll: Bool) {
            guard let sv = enclosingScrollView, let doc = sv.documentView else { return }
            let visible = sv.contentView.documentVisibleRect
            let docH = doc.frame.height
            let docSizeChanged = abs(docH - lastDocHeight) > 1
            if docSizeChanged && lastAtBottom && !(controller?.isLiveScrolling ?? false) {
                // Passive content growth before `scrollToBottom` settles must never falsely unpin the bottom state.
                lastDocHeight = docH
                controller?.scrollToBottom(animated: false)
                return
            }
            lastDocHeight = docH
            let distFromBottom: CGFloat
            if docH <= visible.height + 1 {
                distFromBottom = 0
            } else if doc.isFlipped {
                // Clamp elastic rubber-band overscroll past the bottom to 0 so it never flickers `atBottom`.
                distFromBottom = max(0, docH - visible.maxY)
            } else {
                distFromBottom = max(0, visible.minY)
            }
            let atBottom = distFromBottom <= 44
            // Only unpin when the user actually scrolled up, not from minor layout transitions.
            if !atBottom && lastAtBottom && !fromScroll && !(controller?.isLiveScrolling ?? false) {
                return
            }
            if atBottom != lastAtBottom {
                lastAtBottom = atBottom
                let cb = onAtBottomChanged
                DispatchQueue.main.async { cb(atBottom) }
            }
        }

        private func detach() {
            for t in tokens { NotificationCenter.default.removeObserver(t) }
            tokens.removeAll()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit { detach() }
    }
}
