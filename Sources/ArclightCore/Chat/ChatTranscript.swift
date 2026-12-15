import Foundation

public struct ChatTranscript: Codable, Equatable, Sendable {
    public var items: [ChatItem] = []
    public var history: [JSONValue] = []
    public var cliSession: String?
    public var plan: ChatPlan?
    public var id: String = UUID().uuidString
    public var created: Date = Date()
    public var updated: Date?
    public var name: String?
    public var turns: [ChatTurn] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case items, history, cliSession, plan, id, created, updated, name, turns }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([ChatItem].self, forKey: .items) ?? []
        history = try c.decodeIfPresent([JSONValue].self, forKey: .history) ?? []
        cliSession = try c.decodeIfPresent(String.self, forKey: .cliSession)
        plan = try? c.decodeIfPresent(ChatPlan.self, forKey: .plan)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        turns = (try? c.decodeIfPresent([ChatTurn].self, forKey: .turns)) ?? []
        deduplicateIDs()
    }

    private mutating func deduplicateIDs() {
        var check: Set<String> = []
        if items.allSatisfy({ check.insert($0.id).inserted }) { return }
        let originals = items.map { (id: $0.id, kind: $0.kind, created: $0.created) }
        var used: Set<String> = []
        for i in items.indices {
            let orig = items[i].id
            if used.insert(orig).inserted { continue }
            var suffix = 2
            while !used.insert("\(orig)#\(suffix)").inserted { suffix += 1 }
            let next = "\(orig)#\(suffix)"
            items[i].id = next
            if items[i].choice != nil { items[i].choice?.id = next }
            if items[i].approval != nil { items[i].approval?.id = next }
        }
        for t in turns.indices {
            guard let orig = turns[t].item else { continue }
            let candidates = originals.indices.filter {
                originals[$0].id == orig && (originals[$0].kind == .user || originals[$0].kind == .choice)
            }
            if let match = candidates.last(where: { (originals[$0].created ?? .distantPast) <= turns[t].started })
                ?? candidates.last
            {
                turns[t].item = items[match].id
            }
        }
    }

    public var title: String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        let t = items.first { $0.kind == .user && !$0.text.isEmpty }?.text ?? "New chat"
        let line = t.split(separator: "\n").first.map(String.init) ?? t
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    public static func folder(_ project: URL) -> URL {
        project.appendingPathComponent(ProjectLayout.hiddenFolder).appendingPathComponent("chats")
    }

    public static func file(_ id: String, project: URL) -> URL { folder(project).appendingPathComponent("\(id).json") }

    static func legacyURL(_ project: URL) -> URL {
        project.appendingPathComponent(ProjectLayout.hiddenFolder).appendingPathComponent("chat.json")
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

    public static func load(_ id: String, project: URL) -> ChatTranscript? {
        guard (try? validate(id)) != nil else { return nil }
        return JSONFile.read(ChatTranscript.self, from: file(id, project: project))
    }

    public func save(project: URL) throws {
        guard !items.isEmpty else { return }
        try Self.validate(id)
        try JSONFile.write(self, to: Self.file(id, project: project), encoder: JSONEncoder())
    }

    fileprivate static func validate(_ id: String) throws {
        try SafeName.component(id, what: "chat id")
        guard id.lowercased() != "index" else { throw ModelError.invalid("Reserved chat id") }
    }

    public static func delete(_ id: String, project: URL) throws {
        try validate(id)
        do { try FileManager.default.removeItem(at: file(id, project: project)) } catch let error as CocoaError
            where error.code == .fileNoSuchFile
        { return }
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
        case .choice(var c):
            if items.contains(where: { $0.id == c.id }) {
                let base = c.id
                var suffix = 2
                while items.contains(where: { $0.id == "\(base)#\(suffix)" }) { suffix += 1 }
                c.id = "\(base)#\(suffix)"
            }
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
            !items[(i + 1)...].contains(where: { $0.kind == .user })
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

public struct ChatIndex: Codable, Equatable, Sendable {
    public var active: String?
    public var chats: [ChatTranscript.Summary] = []

    public init() {}

    static func url(_ project: URL) -> URL { ChatTranscript.folder(project).appendingPathComponent("index.json") }

    public static func load(project: URL) -> ChatIndex {
        let fm = FileManager.default
        var index = JSONFile.read(ChatIndex.self, from: url(project)) ?? ChatIndex()
        let legacy = ChatTranscript.legacyURL(project)
        if let t = JSONFile.read(ChatTranscript.self, from: legacy) {
            if t.items.isEmpty {
                try? fm.removeItem(at: legacy)
            } else if (try? ChatTranscript.validate(t.id)) != nil {
                let file = ChatTranscript.file(t.id, project: project)
                if !fm.fileExists(atPath: file.path) {
                    // Keep the original for another attempt if storage is unavailable.
                    do { try t.save(project: project); index.active = t.id } catch { return index }
                }
                if ChatTranscript.load(t.id, project: project) == t {
                    try? fm.removeItem(at: legacy)
                }
            }
        }
        let files =
            (try? fm.contentsOfDirectory(at: ChatTranscript.folder(project), includingPropertiesForKeys: nil)) ?? []
        let ids = Set(
            files.filter { $0.pathExtension == "json" && $0.lastPathComponent != "index.json" }
                .map { $0.deletingPathExtension().lastPathComponent })
        let before = index
        index.chats.removeAll { !ids.contains($0.id) }
        for id in ids.subtracting(index.chats.map(\.id)) {
            if var t = ChatTranscript.load(id, project: project) { t.id = id; index.chats.append(t.summary) }
        }
        index.chats.sort { $0.date > $1.date }
        if let a = index.active, !ids.contains(a) { index.active = nil }
        if index != before { try? index.save(project: project) }  // Rebuildable from the transcripts.
        return index
    }

    public func save(project: URL) throws { try JSONFile.write(self, to: Self.url(project), encoder: JSONEncoder()) }

    public mutating func note(_ s: ChatTranscript.Summary) {
        chats.removeAll { $0.id == s.id }
        chats.append(s)
        chats.sort { $0.date > $1.date }
    }
}
