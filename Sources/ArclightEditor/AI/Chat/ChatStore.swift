import ArclightCore
import Foundation

@Observable final class ChatStore {
    let persistence = ChatPersistence()
    let project: URL
    private(set) var list: [ChatTranscript.Summary] = []
    private(set) var activeID: String = ""
    @ObservationIgnored var note: () -> ChatEditorNote? = { nil }
    @ObservationIgnored var checkpoint: () -> [String: Int]? = { nil }
    @ObservationIgnored var revert: ([String: Int], [String: Int]) -> ChatRestoreResult = { _, _ in .unavailable }
    @ObservationIgnored var frame: () -> URL? = { nil }

    @ObservationIgnored private var index: ChatIndex
    @ObservationIgnored private var open: [String: ChatController] = [:]

    init(project: URL) {
        self.project = project
        index = ChatIndex.load(project: project)
        let first =
            index.active.flatMap { id in index.chats.contains { $0.id == id } ? id : nil } ?? index.chats.first?.id
        activeID = first.map { controller($0).id } ?? adopt(ChatController(project: project)).id
        refresh()
    }

    var active: ChatController { controller(activeID) }

    func controller(_ id: String) -> ChatController {
        if let c = open[id] { return c }
        let loaded = ChatTranscript.load(id, project: project)
        var t = loaded ?? ChatTranscript()
        if loaded == nil && index.chats.contains(where: { $0.id == id }) {
            t.items = [
                ChatItem(
                    kind: .notice,
                    text: "Couldn’t read the saved conversation. A new chat opened to protect the original file.")
            ]
        } else {
            t.id = id
        }
        return adopt(ChatController(project: project, transcript: t))
    }

    @discardableResult private func adopt(_ c: ChatController) -> ChatController {
        c.persistence = persistence
        c.note = { [weak self] in self?.note() }
        c.checkpoint = { [weak self] in self?.checkpoint() }
        c.revert = { [weak self] in self?.revert($0, $1) ?? .unavailable }
        c.frame = { [weak self] in self?.frame() }
        c.onChange = { [weak self, weak c] in
            guard let self, let c else { return }
            if !c.transcript.items.isEmpty { self.index.note(c.transcript.summary) }
            self.refresh()
            self.saveIndex()
        }
        open[c.id] = c
        return c
    }

    func status(_ id: String) -> ChatController.Status { open[id]?.status ?? .idle }

    var runningCount: Int { open.values.filter(\.running).count }

    var limits: ChatLimits? {
        let kind = active.kind
        return open.values.compactMap(\.limits).filter { $0.source == kind }.max { $0.observed < $1.observed }
    }

    func disconnect() {
        for chat in open.values {
            chat.allowedImages = nil
            chat.flushAfterStop = false
            chat.pendingChoiceReply = nil
            let wasRunning = chat.running
            chat.stop()
            if !wasRunning || chat.backend is ACPChatBackend { chat.backend?.close() }
            chat.backend = nil
            chat.tools?.close()
            chat.tools = nil
        }
    }

    func newChat() {
        if active.transcript.items.isEmpty { return }
        select(adopt(ChatController(project: project)).id)
    }

    func select(_ id: String) {
        guard id != activeID else { return }
        if let old = open[activeID], old.transcript.items.isEmpty, old.annotations.isEmpty, old.draft.isEmpty,
            old.pending.isEmpty, !old.running
        {
            open[activeID] = nil
        }
        activeID = controller(id).id
        active.settingsChanged()
        index.active = activeID
        refresh()
        saveIndex()
    }

    func step(_ offset: Int) {
        guard list.count > 1, let i = list.firstIndex(where: { $0.id == activeID }) else { return }
        select(list[((i + offset) % list.count + list.count) % list.count].id)
    }

    func rename(_ id: String, to name: String) { controller(id).rename(name) }

    func delete(_ id: String) {
        if let c = open[id] { c.deleted = true; c.stop(); c.onChange = {} }
        open[id] = nil
        index.chats.removeAll { $0.id == id }
        let p = project
        persistence.submit(id) { try ChatTranscript.delete(id, project: p) }
        if id == activeID {
            activeID = ""
            select(index.chats.first?.id ?? adopt(ChatController(project: project)).id)
        } else {
            refresh()
            saveIndex()
        }
    }

    private func refresh() {
        var l = index.chats
        if !l.contains(where: { $0.id == activeID }), let c = open[activeID] { l.insert(c.transcript.summary, at: 0) }
        if l != list { list = l }
    }

    private func saveIndex() {
        let i = index, p = project
        persistence.submit(".index") { try i.save(project: p) }
    }
}
