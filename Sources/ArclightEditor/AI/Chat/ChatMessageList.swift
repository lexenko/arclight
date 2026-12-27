import AppKit
import ArclightCore
import SwiftUI

struct ChatMessageList: View, Equatable {
    let doc: EditorDocument
    let chat: ChatController
    let items: [ChatItem]
    let running: Bool
    let activity: String?
    let revision: Int
    let turns: [ChatTurn]
    var pendingScrollToken: Int = 0
    @State private var scrollCtrl = ChatScrollController()
    @State private var jumpHover = false
    @State var replyHover = ChatReplyHover()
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
                        if running, let activity, case .item(let last)? = lines.last?.block, last.kind != .approval {
                            if last.kind == .assistant, let plan = chat.transcript.plan, plan.activeIndex != nil,
                                let date = last.created
                            {
                                SwiftUI.TimelineView(.periodic(from: date, by: 5)) { tick in
                                    if tick.date.timeIntervalSince(date) >= 10 {
                                        ChatStudioUpdate(plan: plan, results: [])
                                    }
                                }
                            } else if last.kind != .assistant {
                                ChatWorking(label: activity)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                    .background(ChatScrollObserver(controller: scrollCtrl))
                }
                .onAppear {
                    DispatchQueue.main.async {
                        if let id = chat.pendingItemID, id == lastId {
                            scrollCtrl.holdingPrompt = true
                            proxy.scrollTo(id, anchor: .top)
                        } else {
                            scrollCtrl.pinAndScroll(animated: false)
                        }
                    }
                }
                .onChange(of: chat.pendingItemID) { _, id in
                    if let id {
                        guard scrollCtrl.isPinned else { return }
                        scrollCtrl.holdingPrompt = true
                        withMotion(Motion.snappy) { proxy.scrollTo(id, anchor: .top) }
                    } else {
                        scrollCtrl.holdingPrompt = false
                        scrollCtrl.scheduleFollow()
                    }
                }
                .onChange(of: pendingScrollToken) { _, _ in
                    if let id = chat.pendingItemID {
                        scrollCtrl.holdingPrompt = true
                        withMotion(Motion.snappy) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }
        }
        .onChange(of: items.last?.id) { _, _ in
            if items.last?.kind == .user {
                scrollCtrl.holdingPrompt = false
                scrollCtrl.scheduleFollow()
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
                        reply: line.reply,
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
            if line.endsTurn {
                ChatTurnFooter(turn: line.turn, reply: line.reply, hover: replyHover, copy: ChatRow.copy)
            }
        }
        .contentShape(Rectangle())
        .onHover { replyHover.update($0, on: line) }
    }

    @ViewBuilder
    private var jumpButton: some View {
        if !scrollCtrl.isPinned && !chat.waitingForChoice {
            Button {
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
            .accessibilityLabel("Jump to the latest message")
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
