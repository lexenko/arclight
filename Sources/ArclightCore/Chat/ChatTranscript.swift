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

    enum CodingKeys: String, CodingKey {
        case items, history, historyDestination, cliSession, plan, id, created, updated, name, turns, firstCut
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([ChatItem].self, forKey: .items) ?? []
        historyDestination = try c.decodeIfPresent(String.self, forKey: .historyDestination)
        history = try c.decodeIfPresent([JSONValue].self, forKey: .history) ?? []
        cliSession = try c.decodeIfPresent(String.self, forKey: .cliSession)
        firstCut = try c.decodeIfPresent(Bool.self, forKey: .firstCut)
        plan = try? c.decodeIfPresent(ChatPlan.self, forKey: .plan)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        turns = (try? c.decodeIfPresent([ChatTurn].self, forKey: .turns)) ?? []
        deduplicateIDs()
        restoreLegacyReviewHolds()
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

    public func encode(to encoder: Encoder) throws {
        let t = boundedForPersistence()
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t.items, forKey: .items)
        try c.encode(t.history, forKey: .history)
        try c.encodeIfPresent(t.historyDestination, forKey: .historyDestination)
        try c.encodeIfPresent(t.cliSession, forKey: .cliSession)
        try c.encodeIfPresent(t.plan, forKey: .plan)
        try c.encodeIfPresent(t.firstCut, forKey: .firstCut)
        try c.encode(t.id, forKey: .id)
        try c.encode(t.created, forKey: .created)
        try c.encodeIfPresent(t.updated, forKey: .updated)
        try c.encodeIfPresent(t.name, forKey: .name)
        try c.encode(t.turns, forKey: .turns)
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

    static let inputLimit = 16_384
    static let valueLimit = 2_048

    func boundedForPersistence() -> ChatTranscript {
        var copy = self
        copy.history = Self.compactHistory(history)
        copy.items = items.map { item in
            guard item.kind == .tool, let input = item.input else { return item }
            let bounded = Self.boundedInput(input)
            guard bounded != input else { return item }
            var item = item
            item.input = bounded
            return item
        }
        return copy
    }

    // The API stores a second copy of tool calls alongside the visible chat rows.
    // Keep call IDs, results, user attachments and editable scene JSON intact.
    static func compactHistory(_ history: [JSONValue]) -> [JSONValue] {
        APIChatBackend.trimOldToolImages(history).map { message in
            guard message["role"]?.string == "assistant", var blocks = message["content"]?.array else { return message }
            var changed = false
            for i in blocks.indices {
                guard blocks[i]["type"]?.string == "tool_use", let name = blocks[i]["name"]?.string,
                    ["asset_write", "symbol_save", "workspace_tool"].contains(name),
                    var input = blocks[i]["input"]?.object
                else { continue }
                let nested = name == "workspace_tool"
                if nested && input["name"]?.string != "symbol_save" { continue }
                var fields = nested ? input["arguments"]?.object ?? [:] : input
                let keys = name == "asset_write" ? ["base64", "svg"] : ["path"]
                guard keys.contains(where: { (fields[$0]?.string?.utf8.count ?? 0) > inputLimit }) else { continue }
                for key in keys {
                    if let value = fields[key]?.string, value.utf8.count > inputLimit {
                        fields[key] = .string(elisionNote(value.utf8.count))
                    }
                }
                if nested { input["arguments"] = .object(fields) } else { input = fields }
                var block = blocks[i].object ?? [:]
                block["input"] = .object(input)
                blocks[i] = .object(block)
                changed = true
            }
            guard changed else { return message }
            var updated = message.object ?? [:]
            updated["content"] = .array(blocks)
            return .object(updated)
        }
    }

    // Bulky payloads (base64 assets, inline SVG) are elided whole, never truncated, so no
    // fragment of the payload survives on disk or in the reopened chat.
    static func boundedInput(_ input: String) -> String {
        guard input.utf8.count > inputLimit else { return input }
        if let value = try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8)) {
            let compact = ChatPrompt.compact(elidingBulkyStrings(value))
            if compact.utf8.count <= inputLimit { return compact }
        }
        return elisionNote(input.utf8.count)
    }

    private static func elidingBulkyStrings(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let s): return s.utf8.count > valueLimit ? .string(elisionNote(s.utf8.count)) : value
        case .array(let a): return .array(a.map { elidingBulkyStrings($0) })
        case .object(let o): return .object(o.mapValues { elidingBulkyStrings($0) })
        default: return value
        }
    }

    static func elisionNote(_ bytes: Int) -> String {
        if bytes < 1024 { return "<elided \(bytes) B>" }
        if bytes < 1_048_576 { return "<elided \(bytes / 1024) KB>" }
        return String(format: "<elided %.1f MB>", Double(bytes) / 1_048_576)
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
        case .reviewHeld(let hold):
            var item = ChatItem(kind: .notice, text: hold.message, created: now)
            item.reviewHold = hold
            items.append(item)
            plan?.waiting = false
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
                // save() elides bulky tool inputs, so compare against the bounded form.
                if ChatTranscript.load(t.id, project: project) == t.boundedForPersistence() {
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
