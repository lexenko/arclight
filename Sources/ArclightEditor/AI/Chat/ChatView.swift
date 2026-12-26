import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @State private var notes = NotePresenter()
    let doc: EditorDocument
    let chat: ChatController
    @State private var dropping = false
    @State private var pendingJump = 0
    @State private var composerFocus = 0
    @State private var audioConsent = false

    private var needsComposer: Bool {
        chat.hasCredentials || chat.running || !chat.transcript.items.isEmpty || !chat.draft.isEmpty
            || !chat.pending.isEmpty || !chat.annotations.isEmpty || !chat.queue.isEmpty
    }

    private func selectionBar(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        HStack {
            Label(title, systemImage: icon)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            if doc.canDirectMoment {
                Button("Direct…") { doc.openMoment() }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .accessibilityLabel("Direct a Moment")
                    .help("Review changes to the selection before applying (⇧R)")
            }
            Button("Add note", action: action).buttonStyle(
                PillButtonStyle(compact: true))
            IconButton(symbol: "xmark", help: "Clear selection") {
                doc.selectedSound = nil
                doc.selection = nil
            }
            .accessibilityLabel("Clear selection")
        }.font(UI.small).foregroundStyle(UI.label2).padding(.horizontal, 14).padding(.vertical, 5)
    }

    var body: some View {
        VStack(spacing: 0) {
            if chat.audioChatGrant != nil || chat.preparedAudio != nil {
                HStack {
                    Label("Codex can review project audio", systemImage: "waveform")
                    Spacer()
                    Button("Revoke") { chat.revokeChatAudio() }
                        .buttonStyle(PillButtonStyle(compact: true))
                }.font(UI.small).foregroundStyle(UI.label2).padding(.horizontal, 12).padding(.vertical, 4)
            } else if chat.kind == .codex && !chat.running {
                Button {
                    audioConsent.toggle()
                } label: {
                    Label("Allow audio review for this chat…", systemImage: "waveform")
                        .font(UI.small).foregroundStyle(UI.label2)
                }
                .buttonStyle(.plain).cursor(.pointingHand).padding(.vertical, 6)
                .fastPopover(isPresented: $audioConsent, edge: .bottom, align: .center) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Audio review in Codex").font(UI.font.weight(.semibold))
                        Text(
                            "Send excerpts of up to 15 seconds each from any project scene or draft to Codex across replies. Audio becomes part of this chat. Revoke at any time. Stops when you cancel or the connection closes."
                        )
                        .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Cancel") { audioConsent = false }
                            Spacer()
                            Button("Allow for this chat") {
                                chat.firstCutPermissions.audioReview = false
                                chat.preparedAudio = .current(.codex)
                                audioConsent = false
                            }.buttonStyle(PillButtonStyle(primary: true))
                        }
                    }.padding(12).frame(width: 265)
                }
            }
            ChatProgress(chat: chat).animation(UI.fade, value: chat.transcript.plan == nil && chat.activity == nil)
            if chat.transcript.items.isEmpty {
                ScrollView { ChatEmptyState(chat: chat) { composerFocus += 1 } }
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ChatMessageList(
                    doc: doc, chat: chat, items: chat.transcript.items, running: chat.running,
                    activity: chat.activity, revision: chat.revision,
                    turns: chat.transcript.turns, pendingScrollToken: pendingJump
                )
                .equatable()
            }
            if let failure = chat.persistence.failure {
                HStack {
                    Label("Chat changes haven’t been saved", systemImage: "exclamationmark.triangle").font(UI.small)
                        .foregroundStyle(UI.warning).help(failure)
                    Spacer()
                    Button("Retry") { chat.persistence.retryAndFlush() }.buttonStyle(PillButtonStyle(compact: true))
                }.padding(8)
            }
            if chat.limitedBackend == chat.kind {
                HStack {
                    Text("Usage limit reached").font(UI.small).foregroundStyle(UI.warning)
                    HarnessMenu(selected: chat.kind)
                }.padding(6)
            }
            if doc.soundStudio.active, let range = doc.soundStudio.range {
                HStack(spacing: 8) {
                    Label(
                        TransportBar.timecode(range.startSeconds) + " – " + TransportBar.timecode(range.endSeconds),
                        systemImage: "selection.pin.in.out"
                    )
                    .font(UI.monoSmall).foregroundStyle(UI.label2).lineLimit(1)
                    Spacer()
                    Button("Direct…") { doc.openMoment() }.buttonStyle(PillButtonStyle(compact: true))
                        .help("Review a Foley change to this passage (⇧R)")
                    IconButton(symbol: "xmark", help: "Clear passage") { doc.clearSoundRange() }
                }
                .padding(.horizontal, 14).padding(.vertical, 5)
            } else if let id = doc.selectedSound {
                selectionBar(id == EditorDocument.sceneAudioId ? "Scene audio" : id, icon: "waveform") {
                    notes.begin(chat, doc.soundNoteReferences(id))
                }
            } else if !doc.selectedLayerIds.isEmpty {
                selectionBar(doc.selectedLayerIds.sorted().joined(separator: ", "), icon: "scope") {
                    notes.begin(chat, doc.layerNoteReferences())
                }
            }
            waitingBanner
            if needsComposer { ChatInput(chat: chat, focusRequest: composerFocus) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.chatProject, chat.project)
        .environment(\.quoteChat, chat)
        .modifier(QuickNoteHost(presenter: notes))
        .task(id: chat.transcript.turns.last?.finished) {
            await chat.loadCodexMetrics()
        }
        .onChange(of: chat.pendingItemID) { _, _ in chat.replyingToChoice = false }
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
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in chat.settingsChanged() }
    }

    @ViewBuilder
    private var waitingBanner: some View {
        if let choice = chat.transcript.pendingChoice {
            VStack(alignment: .leading, spacing: 4) {
                ChoiceBanner(
                    choice: choice, replying: chat.replyingToChoice,
                    toggle: { chat.replyingToChoice.toggle() }, show: { pendingJump += 1 },
                    canReply: chat.hasCredentials
                )
                if chat.replyingToChoice {
                    let count = chat.frameNotes.notes(for: choice).count
                    if count > 0 {
                        Text(count == 1 ? "Includes 1 frame comment" : "Includes \(count) frame comments")
                            .font(UI.small).foregroundStyle(UI.label2)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(UI.raised.opacity(0.6))
            .overlay(alignment: .bottom) { Hairline() }
        } else if let approval = chat.transcript.pendingApproval {
            HStack(spacing: 7) {
                Image(systemName: "lock.shield").font(.system(size: 10)).foregroundStyle(UI.warning)
                Text("Approval needed").font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                Text(approval.tool).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(UI.dim)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Button("Show") { pendingJump += 1 }.buttonStyle(PillButtonStyle(compact: true))
                    .help("Scroll to the approval")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(UI.raised.opacity(0.6))
            .overlay(alignment: .bottom) { Hairline() }
        } else if !chat.running, let hold = chat.transcript.pendingReview {
            ReviewBanner(doc: doc, chat: chat, hold: hold)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(UI.raised.opacity(0.6))
                .overlay(alignment: .bottom) { Hairline() }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    static func date(_ d: Date) -> String { dateFormatter.string(from: d) }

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

private struct ChatBannerLayout<Status: View, Actions: View>: View {
    let status: Status
    let actions: Actions
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                status.fixedSize()
                Spacer(minLength: 0)
                actions.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                status
                actions
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReviewBanner: View {
    let doc: EditorDocument
    let chat: ChatController
    let hold: ReviewHold
    @StateObject private var frames = ChoiceFrames()
    @State private var viewing = false

    var body: some View {
        ChatBannerLayout(status: status, actions: actions)
            .sheet(isPresented: $viewing, onDismiss: { frames.cancelAll() }) {
                if let draft = hold.draft {
                    ChoiceViewer(
                        doc: doc, chat: chat, frames: frames, choice: preview(draft),
                        picked: .constant([]), comment: .constant(""), waiting: false,
                        index: 0, toggle: { _ in }, confirm: {})
                }
            }
    }

    private func preview(_ card: ChatChoice) -> ChatChoice {
        var draft = card
        draft.question = "Draft · " + hold.title
        return draft
    }

    private var status: some View {
        Label(hold.title, systemImage: "exclamationmark.circle")
            .font(UI.small.weight(.medium)).foregroundStyle(UI.warning)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if hold.draft != nil {
                Button("View draft") { viewing = true }.buttonStyle(PillButtonStyle(compact: true))
                    .help("Inspect the current draft without approving it")
            }
            if chat.kind == .codex && ChatSettings.independentReview {
                Button(hold.needsRevision ? "Revise" : "Retry review") {
                    guard !chat.running, chat.transcript.pendingReview == hold else { return }
                    chat.post(hold.retryRequest, files: [])
                }.buttonStyle(PillButtonStyle(primary: true, compact: true))
                    .disabled(!Pref.chatEnabled || !chat.hasCredentials)
                    .help("Send a new request to the agent. Uses your model allowance.")
            } else {
                Button("Review settings") { ChatSettingsLink.open() }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .help("Enable independent art review with Codex to retry")
            }
            Button {
                chat.transcript.dismissReview()
                chat.revision += 1
                chat.persist()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain).help("Dismiss without approving the draft")
        }
    }
}

struct ChoiceBanner: View {
    let choice: ChatChoice
    let replying: Bool
    let toggle: () -> Void
    let show: () -> Void
    var canReply = true

    var body: some View {
        ChatBannerLayout(status: status, actions: actions)
    }

    private var status: some View {
        HStack(spacing: 6) {
            Image(systemName: replying ? "arrowshape.turn.up.left.fill" : ChoiceCard.symbol(choice.stage))
                .font(.system(size: 11)).foregroundStyle(UI.ai)
            Text(choice.stage.label + (replying ? " reply" : " ready"))
                .font(UI.small.weight(.medium)).foregroundStyle(UI.text)
        }
        .help(choice.question)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if canReply || replying {
                Button(replying ? "Cancel reply" : "Reply in chat", action: toggle)
                    .buttonStyle(PillButtonStyle(primary: replying, compact: true))
                    .help(
                        replying ? "Send your next message separately" : "Use your next message to answer this choice")
            }
            Button("Show", action: show).buttonStyle(PillButtonStyle(compact: true))
                .accessibilityLabel("Show " + choice.stage.label.lowercased())
                .help("Scroll to the choice")
        }
    }
}

private struct ChatMessageList: View, Equatable {
    let doc: EditorDocument
    let chat: ChatController
    let items: [ChatItem]
    let running: Bool
    let activity: String?
    let revision: Int
    let turns: [ChatTurn]
    var pendingScrollToken: Int = 0
    @State private var pinned = true
    @State private var scrollCtrl = ChatScrollController()
    @State private var jumpHover = false
    @State private var editingItemID: String?
    @State private var editDraft = ""

    static func == (a: Self, b: Self) -> Bool {
        a.revision == b.revision && a.running == b.running && a.activity == b.activity
            && a.items.count == b.items.count && a.chat === b.chat && a.turns.count == b.turns.count
            && a.pendingScrollToken == b.pendingScrollToken
    }

    var body: some View {
        let lastId = items.last?.id
        let lines = ChatLine.lines(items, turns: turns, running: running)
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    // A live work group can grow by several screens. Lazy height estimates
                    // move the bottom even when the last preview hasn't changed.
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { line in row(for: line, lastId: lastId).id(line.id) }
                        if running, let activity, case .item(let last)? = lines.last?.block, last.kind != .assistant,
                            last.kind != .approval
                        {
                            ChatWorking(label: activity)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                    .background(
                        ChatScrollObserver(controller: scrollCtrl) { atBottom in
                            if pinned != atBottom { pinned = atBottom }
                        })
                }
                .onAppear {
                    DispatchQueue.main.async {
                        if let id = chat.pendingItemID, id == lastId {
                            scrollCtrl.setPinned(false)
                            proxy.scrollTo(id, anchor: .top)
                        } else {
                            scrollCtrl.pinAndScroll(animated: false)
                        }
                    }
                }
                .onChange(of: chat.pendingItemID) { _, id in
                    if let id {
                        scrollCtrl.setPinned(false)
                        withMotion(Motion.snappy) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
                .onChange(of: pendingScrollToken) { _, _ in
                    if let id = chat.pendingItemID {
                        withMotion(Motion.snappy) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
        }
        .onChange(of: items.last?.id) { _, _ in
            if items.last?.kind == .user {
                pinned = true
                DispatchQueue.main.async { scrollCtrl.pinAndScroll(animated: false) }
            }
        }
        .onChange(of: running) { _, now in
            if now { editingItemID = nil }
        }
        .overlay(alignment: .bottom) { jumpButton }
    }

    @ViewBuilder
    private func row(for line: ChatLine, lastId: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let d = line.day { ChatDayDivider(title: d) }
            switch line.block {
            case .item(let item):
                if item.kind == .choice, let c = item.choice {
                    ChoiceCard(doc: doc, chat: chat, choice: c, running: running)
                } else if item.kind == .approval, let a = item.approval {
                    ApprovalCard(chat: chat, approval: a, resolved: item.ok != nil, allowed: item.ok == true)
                } else {
                    ChatRow(
                        item: item, live: running && item.id == lastId, author: line.author,
                        model: line.model,
                        turn: item.kind == .assistant && line.endsTurn ? line.turn : nil,
                        canGoBack: !running && item.checkpoint != nil,
                        isEditing: !running && editingItemID == item.id,
                        editDraft: $editDraft,
                        editFrom: {
                            editDraft = item.text
                            editingItemID = item.id
                        },
                        commitEdit: {
                            if chat.commitInlineEdit(item, newText: editDraft) { editingItemID = nil }
                        },
                        cancelEdit: { editingItemID = nil },
                        revert: { chat.revertTurn(item) }
                    )
                    .equatable()
                }
            case .work(let steps):
                let active = running && activity != nil && steps.last?.id == lastId
                ChatWorkGroup(steps: steps, live: active, plan: active ? chat.transcript.plan : nil)
                    .equatable()
            }
            if let t = line.turn, line.endsTurn, !line.isReply {
                ChatTurnFooter(turn: t)
            }
        }
    }

    @ViewBuilder
    private var jumpButton: some View {
        if !pinned && !chat.waitingForChoice {
            Button {
                pinned = true
                scrollCtrl.pinAndScroll(animated: true)
            } label: {
                HStack(spacing: 5) {
                    if running, let activity {
                        ProgressView().controlSize(.mini)
                        Text(activity).font(UI.small)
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

private struct ChatWorking: View {
    let label: String
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(label + "…").font(UI.small).foregroundStyle(UI.dim).shimmering()
        }
    }
}

enum ChatSettingsLink {
    static func open() { (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI") }
}

final class Boxed<T> {
    let value: T
    init(_ v: T) { value = v }
}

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
