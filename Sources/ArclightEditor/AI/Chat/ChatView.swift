import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @State private var notes = NotePresenter()
    let doc: EditorDocument
    let chat: ChatController
    @State private var dropping = false

    var body: some View {
        VStack(spacing: 0) {
            ChatProgress(chat: chat).animation(UI.fade, value: chat.transcript.plan == nil && chat.activity == nil)
            if chat.transcript.items.isEmpty {
                ScrollView { ChatEmptyState(chat: chat) }.frame(maxHeight: .infinity, alignment: .top)
            } else {
                ChatMessageList(
                    doc: doc, chat: chat, items: chat.transcript.items, running: chat.running,
                    activity: chat.activity, liveSpeed: chat.liveTokensPerSecond, revision: chat.revision,
                    turns: chat.transcript.turns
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
            if !doc.selectedLayerIds.isEmpty {
                HStack {
                    Label(doc.selectedLayerIds.sorted().joined(separator: ", "), systemImage: "scope")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Add note") { notes.begin(chat, doc.layerNoteReferences()) }.buttonStyle(
                        PillButtonStyle(compact: true))
                    Button {
                        doc.selection = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain).help("Clear selection")
                }.font(UI.small).foregroundStyle(UI.label2).padding(.horizontal, 14).padding(.vertical, 5)
            }
            ChatInput(chat: chat)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.chatProject, chat.project)
        .environment(\.quoteChat, chat)
        .modifier(QuickNoteHost(presenter: notes))
        .task(id: chat.transcript.turns.last?.finished) {
            await chat.loadCodexMetrics()
        }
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

private struct ChatMessageList: View, Equatable {
    let doc: EditorDocument
    let chat: ChatController
    let items: [ChatItem]
    let running: Bool
    let activity: String?
    let liveSpeed: Double?
    let revision: Int
    let turns: [ChatTurn]
    @State private var pinned = true
    @State private var scrollCtrl = ChatScrollController()
    @State private var hoveredLine: String?
    @State private var jumpHover = false
    @State private var editingItemID: String?
    @State private var editDraft = ""

    private var liveSpeedInt: Int? { running ? liveSpeed.map { Int($0.rounded()) } : nil }

    static func == (a: Self, b: Self) -> Bool {
        a.revision == b.revision && a.running == b.running && a.activity == b.activity
            && a.liveSpeedInt == b.liveSpeedInt
            && a.items.count == b.items.count && a.chat === b.chat && a.turns.count == b.turns.count
    }

    var body: some View {
        let lastId = items.last?.id
        let lines = ChatLine.lines(items, turns: turns, running: running)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(lines) { line in row(for: line, lastId: lastId) }
                if running, case .item(let last)? = lines.last?.block, last.kind != .assistant {
                    ChatWorking(label: activity, liveSpeed: liveSpeed)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(
                ChatScrollObserver(controller: scrollCtrl) { atBottom in
                    if pinned != atBottom { pinned = atBottom }
                })
        }
        .onChange(of: revision) { _, _ in
            if scrollCtrl.isPinned, !scrollCtrl.isLiveScrolling {
                DispatchQueue.main.async {
                    if scrollCtrl.isPinned, !scrollCtrl.isLiveScrolling {
                        scrollCtrl.scrollToBottom(animated: false)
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
        .onAppear {
            DispatchQueue.main.async { scrollCtrl.pinAndScroll(animated: false) }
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
                        cancelEdit: { editingItemID = nil },
                        revert: { chat.revertTurn(item) }
                    )
                    .equatable()
                }
            case .work(let steps):
                ChatWorkGroup(steps: steps, live: running && steps.last?.id == lastId, liveSpeed: liveSpeed)
                    .equatable()
            }
            if let t = line.turn, !line.isReply {
                Group { if hoveredLine == line.id { ChatTurnFooter(turn: t) } else { Color.clear } }
                    .frame(height: 16)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoveredLine = line.id } else if hoveredLine == line.id { hoveredLine = nil }
        }
    }

    @ViewBuilder
    private var jumpButton: some View {
        if !pinned {
            Button {
                pinned = true
                scrollCtrl.pinAndScroll(animated: true)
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
