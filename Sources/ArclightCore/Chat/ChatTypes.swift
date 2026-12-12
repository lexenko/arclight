import Foundation

public enum ChatModel: String, CaseIterable, Codable, Sendable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    public var label: String {
        switch self {
        case .opus: return "Opus 5.5"
        case .sonnet: return "Sonnet 5.5"
        case .haiku: return "Haiku 5.5"
        }
    }

    var hasServerFallback: Bool { self != .haiku }
}

public enum ChatEffort: String, CaseIterable, Codable, Sendable {
    case low, medium, high
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

public enum ChatBackendKind: String, Codable, Sendable {
    case api, cli, hermes
}

public enum ChatEvent: Sendable, Equatable {
    case text(String)
    case thinking(String)
    case toolStart(id: String, name: String, input: String)
    case toolEnd(id: String, ok: Bool, summary: String, image: Data?)
    case notice(String)
    case choice(ChatChoice)
    case approval(ChatApproval)
    case plan(ChatPlan)
    case usage(ChatUsage)
    case limits(ChatLimits)
}

public struct ChatItem: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case user, assistant, thinking, tool, notice, error, choice, approval
    }
    public var id: String
    public var kind: Kind
    public var text: String
    public var tool: String?
    public var input: String?
    public var ok: Bool?
    public var image: Data?
    public var choice: ChatChoice?
    public var approval: ChatApproval?
    public var attachments: [ChatAttachment]?
    public var started: Date?
    public var duration: Double?
    public var created: Date?
    public var checkpoint: [String: Int]?
    public var historyCount: Int?

    public init(
        id: String = UUID().uuidString, kind: Kind, text: String, tool: String? = nil, input: String? = nil,
        ok: Bool? = nil, choice: ChatChoice? = nil, attachments: [ChatAttachment]? = nil, created: Date? = Date()
    ) {
        self.id = id; self.kind = kind; self.text = text; self.tool = tool; self.input = input; self.ok = ok
        self.choice = choice
        self.attachments = attachments
        self.created = created
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, text, tool, input, ok, choice, approval, attachments, started, duration, created, checkpoint
        case historyCount
    }
}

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
        JSONFile.read(ChatTranscript.self, from: file(id, project: project))
    }

    public func save(project: URL) {
        guard !items.isEmpty else { return }
        try? JSONFile.write(self, to: Self.file(id, project: project), encoder: JSONEncoder())
    }

    public static func delete(_ id: String, project: URL) {
        try? FileManager.default.removeItem(at: file(id, project: project))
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
            if let i = items.lastIndex(where: { $0.id == id }) {
                items[i].ok = ok; items[i].text = summary; items[i].image = image
                if let t = items[i].created { items[i].duration = max(0, now.timeIntervalSince(t)) }
            }
        case .notice(let s): items.append(ChatItem(kind: .notice, text: s, created: now))
        case .choice(let c):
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
        guard let t = turns.last(where: { $0.context != nil }), let used = t.context else { return nil }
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
            if !t.items.isEmpty, !fm.fileExists(atPath: ChatTranscript.file(t.id, project: project).path) {
                t.save(project: project)
                index.active = t.id
            }
            if t.items.isEmpty || fm.fileExists(atPath: ChatTranscript.file(t.id, project: project).path) {
                try? fm.removeItem(at: legacy)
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
        if index != before { index.save(project: project) }
        return index
    }

    public func save(project: URL) { try? JSONFile.write(self, to: Self.url(project), encoder: JSONEncoder()) }

    public mutating func note(_ s: ChatTranscript.Summary) {
        chats.removeAll { $0.id == s.id }
        chats.append(s)
        chats.sort { $0.date > $1.date }
    }
}

public enum ChatSettings {
    struct Stored: Codable {
        var model: ChatModel?
        var effort: ChatEffort?
        var backend: ChatBackendKind?
        var cliPath: String?
        var hermesPath: String?
        var hermesModel: String?
        var direction: [ChatChoice.Stage]?
        var web: Bool?
    }

    @TaskLocal private static var taskURL: URL?

    public static func withOverrideURL<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try $taskURL.withValue(url, operation: body)
    }

    nonisolated(unsafe) public static var overrideURL: URL? { didSet { memo = nil } }
    nonisolated(unsafe) private static var memo: Stored?
    static var url: URL { taskURL ?? overrideURL ?? AppPaths.support.appendingPathComponent("chat-settings.json") }

    static func read() -> Stored {
        if taskURL != nil {
            return JSONFile.read(Stored.self, from: url) ?? Stored()
        }
        if let m = memo { return m }
        let s = JSONFile.read(Stored.self, from: url) ?? Stored()
        memo = s
        return s
    }

    static func update(_ f: (inout Stored) -> Void) {
        var s = read()
        f(&s)
        if taskURL == nil { memo = s }
        try? JSONFile.write(s, to: url)
    }

    public static var model: ChatModel {
        get { read().model ?? .opus }
        set { update { $0.model = newValue } }
    }

    public static var effort: ChatEffort {
        get { read().effort ?? .medium }
        set { update { $0.effort = newValue } }
    }

    public static var backend: ChatBackendKind {
        get { read().backend ?? .api }
        set { update { $0.backend = newValue } }
    }

    public static var directionStages: [ChatChoice.Stage] {
        get { (read().direction ?? ChatChoice.Stage.direction).filter(ChatChoice.Stage.direction.contains) }
        set { update { $0.direction = ChatChoice.Stage.direction.filter(newValue.contains) } }
    }

    public static var webSearch: Bool {
        get { read().web ?? true }
        set { update { $0.web = newValue } }
    }

    public static var cliPath: String {
        get { read().cliPath ?? "" }
        set { update { $0.cliPath = newValue.isEmpty ? nil : newValue } }
    }

    public static var hermesPath: String {
        get { read().hermesPath ?? "" }
        set { update { $0.hermesPath = newValue.isEmpty ? nil : newValue } }
    }

    public static var hermesModel: String {
        get { read().hermesModel ?? "" }
        set { update { $0.hermesModel = newValue.isEmpty ? nil : newValue } }
    }

    public static func cliAllowed(
        defaults: UserDefaults = .standard, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        if let v = environment["ARCLIGHT_EXPERIMENTAL_CLI_CHAT"] { return v == "1" || v.lowercased() == "true" }
        return defaults.bool(forKey: cliFlagKey)
    }

    public static let cliFlagKey = "experimental.cliChat"
}
