import Foundation

public struct ChatTranscript: Codable, Equatable, Sendable {
    public var items: [ChatItem] = []
    public var history: [JSONValue] = []
    public var historyDestination: String?
    public var cliSession: String?
    public var plan: ChatPlan?
    /// Opt into direct work for this conversation without changing other chats' checkpoints.
    public var firstCut: Bool?
    public var id: String = UUID().uuidString
    public var created: Date = Date()
    public var updated: Date?
    public var name: String?
    public var turns: [ChatTurn] = []

    public init() {}

    public var title: String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        let t = items.first { $0.kind == .user && !$0.text.isEmpty }?.text ?? "New chat"
        let line = t.split(separator: "\n").first.map(String.init) ?? t
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    public struct Summary: Identifiable, Equatable, Codable, Sendable {
        public var id: String
        public var title: String
        public var date: Date
        public var messages: Int

        public init(id: String, title: String, date: Date, messages: Int) {
            self.id = id; self.title = title; self.date = date; self.messages = messages
        }
    }

    public var summary: Summary {
        Summary(id: id, title: title, date: updated ?? created, messages: items.filter { $0.kind == .user }.count)
    }

    public mutating func apply(_ e: ChatEvent, now: Date = Date()) {
        switch e {
        case .thinking, .usage, .limits: break
        default: endThinking(now: now)
        }
        switch e {
        case .text(let s): extend(.assistant, s, now: now)
        case .thinking(let s):
            extend(.thinking, s, now: now)
            if items[items.count - 1].started == nil { items[items.count - 1].started = now }
        case .toolStart(let id, let name, let input):
            items.append(ChatItem(id: id, kind: .tool, text: "", tool: name, input: input, created: now))
            turns[openTurn(now)].tools += 1
        case .toolEnd(let id, let ok, let summary, let image):
            if let i = items.lastIndex(where: { $0.id == id && $0.kind == .tool }) {
                items[i].ok = ok; items[i].text = summary; items[i].image = image
                if let t = items[i].created { items[i].duration = max(0, now.timeIntervalSince(t)) }
            }
        case .notice(let s): items.append(ChatItem(kind: .notice, text: s, created: now))
        case .reviewHeld(let hold):
            var item = ChatItem(kind: .notice, text: hold.message, created: now)
            item.reviewHold = hold
            items.append(item)
            plan?.waiting = false
        case .choice(var c):
            c.id = ChatItemIDs.available(c.id, in: items)
            items.append(ChatItem(id: c.id, kind: .choice, text: c.question, choice: c, created: now))
            plan?.waiting = true
        case .approval(let a):
            var item = ChatItem(id: a.id, kind: .approval, text: "", tool: a.tool, input: a.detail, created: now)
            item.approval = a
            items.append(item)
        case .plan(let p): plan = p
        case .usage(let u):
            let i = openTurn(now)
            turns[i].add(u)
            if u.scope == .turn, u.cost == nil, let total = u.sessionCost {
                let before = turns[..<i].last { $0.backend == turns[i].backend && $0.sessionCost != nil }?.sessionCost
                turns[i].cost = before.map { total >= $0 ? total - $0 : total } ?? total
            }
        case .limits: break
        }
    }

    public mutating func beginTurn(item: String?, backend: ChatBackendKind, model: String, now: Date = Date()) {
        endTurn(.stopped, now: now)
        turns.append(ChatTurn(item: item, backend: backend, model: model, started: now))
    }

    public mutating func endTurn(_ outcome: ChatTurn.Outcome, now: Date = Date()) {
        guard let i = turns.indices.last, turns[i].finished == nil else { return }
        turns[i].finished = max(now, turns[i].started)
        turns[i].outcome = outcome
    }

    /// A disconnected tool or approval can no longer complete. Leave questions
    /// intact so the user can still respond to them after reopening the chat.
    package mutating func closeUnfinishedActions() {
        for i in items.indices where items[i].ok == nil && (items[i].kind == .tool || items[i].kind == .approval) {
            items[i].ok = false
        }
    }

    public mutating func closeAbandonedTurn() {
        guard let t = turns.last, t.finished == nil else { return }
        endTurn(.stopped, now: max(t.started, updated ?? t.started))
    }

    public var currentTurn: ChatTurn? { turns.last.flatMap { $0.finished == nil ? $0 : nil } }

    public func turn(for item: String) -> ChatTurn? { turns.last { $0.item == item } }

    public var totalTokens: ChatTokens { turns.reduce(ChatTokens()) { $0 + $1.tokens } }

    public var totalCost: Double? {
        let known = turns.compactMap(\.cost)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    public var context: ChatContext? {
        guard let t = turns.last(where: { !$0.running || $0.context != nil }), let used = t.context,
            t.backend == turns.last?.backend, t.model == turns.last?.model
        else { return nil }
        let window =
            t.contextWindow
            ?? turns.last(where: { $0.model == t.model && $0.backend == t.backend && $0.contextWindow != nil })?
            .contextWindow
            ?? t.model.flatMap(ChatPricing.contextWindow)
        return ChatContext(used: used, window: window, model: t.model)
    }

    private mutating func openTurn(_ now: Date) -> Int {
        if let i = turns.indices.last, turns[i].finished == nil { return i }
        let item = items.last { $0.kind == .user }?.id
        turns.append(ChatTurn(item: item, backend: nil, model: nil, started: now))
        return turns.count - 1
    }

    public var pendingChoice: ChatChoice? {
        guard let i = items.lastIndex(where: { $0.kind == .choice }), let c = items[i].choice, c.answer == nil,
            !items[(i + 1)...].contains(where: { $0.kind == .user && $0.preservesChoice != true })
        else { return nil }
        return c
    }

    public mutating func answer(_ id: String, _ a: ChatChoice.Answer) {
        if let i = items.lastIndex(where: { $0.id == id && $0.kind == .choice }) { items[i].choice?.answer = a }
    }

    public mutating func clearAnswer(_ id: String) {
        if let i = items.lastIndex(where: { $0.id == id && $0.kind == .choice }) { items[i].choice?.answer = nil }
    }

    public var pendingApproval: ChatApproval? {
        guard let i = items.lastIndex(where: { $0.kind == .approval }), items[i].ok == nil else { return nil }
        return items[i].approval
    }

    public mutating func resolveApproval(_ id: String, option: ChatApproval.Option?) {
        guard let i = items.lastIndex(where: { $0.id == id && $0.kind == .approval }) else { return }
        items[i].approval?.answer = option?.id
        items[i].ok = option?.allows ?? false
    }

    public mutating func endThinking(now: Date = Date()) {
        guard let i = items.indices.last, items[i].kind == .thinking, items[i].duration == nil else { return }
        items[i].duration = max(0, now.timeIntervalSince(items[i].started ?? now))
    }

    private mutating func extend(_ kind: ChatItem.Kind, _ s: String, now: Date) {
        if let last = items.last, last.kind == kind {
            items[items.count - 1].text += s
        } else {
            items.append(ChatItem(kind: kind, text: s, created: now))
        }
    }
}
