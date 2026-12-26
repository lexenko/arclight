import Foundation

extension JSONValue {
    /// Wire counts and content indexes are whole, nonnegative numbers. Reject
    /// malformed provider data before conversion or arithmetic on token totals.
    var chatCount: Int? {
        if case .bool = self { return nil }
        guard let raw = double, let n = Int(exactly: raw), (0...SafeNumber.maxCount).contains(n) else { return nil }
        return n
    }
}

public struct ChatTokens: Codable, Equatable, Sendable {
    public var input = 0
    public var output = 0
    public var cacheRead = 0
    public var cacheWrite = 0

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0) {
        self.input = input; self.output = output; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite
    }

    public var prompt: Int { input + cacheRead + cacheWrite }
    public var total: Int { prompt + output }
    public var isEmpty: Bool { total == 0 }

    public static func + (a: ChatTokens, b: ChatTokens) -> ChatTokens {
        ChatTokens(
            input: a.input + b.input, output: a.output + b.output, cacheRead: a.cacheRead + b.cacheRead,
            cacheWrite: a.cacheWrite + b.cacheWrite)
    }

    public static func += (a: inout ChatTokens, b: ChatTokens) { a = a + b }

    mutating func merge(api u: JSONValue) {
        if let v = u["input_tokens"]?.chatCount { input = v }
        if let v = u["output_tokens"]?.chatCount { output = v }
        if let v = u["cache_read_input_tokens"]?.chatCount { cacheRead = v }
        if let v = u["cache_creation_input_tokens"]?.chatCount { cacheWrite = v }
    }

    init(cliModelUsage m: JSONValue) {
        self.init(
            input: m["inputTokens"]?.chatCount ?? 0, output: m["outputTokens"]?.chatCount ?? 0,
            cacheRead: m["cacheReadInputTokens"]?.chatCount ?? 0,
            cacheWrite: m["cacheCreationInputTokens"]?.chatCount ?? 0)
    }

    enum CodingKeys: String, CodingKey { case input, output, cacheRead, cacheWrite }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        input = try c.decodeIfPresent(Int.self, forKey: .input) ?? 0
        output = try c.decodeIfPresent(Int.self, forKey: .output) ?? 0
        cacheRead = try c.decodeIfPresent(Int.self, forKey: .cacheRead) ?? 0
        cacheWrite = try c.decodeIfPresent(Int.self, forKey: .cacheWrite) ?? 0
    }
}

public struct ChatUsage: Equatable, Sendable {
    public enum Scope: Sendable {
        case request, occupancy
        case turn
    }

    public var scope: Scope
    public var model: String?
    public var tokens: ChatTokens
    var authorTokens: ChatTokens?
    public var webSearches: Int
    public var cost: Double?
    public var requests: Int?
    public var modelTime: Double?
    public var contextWindow: Int?
    public var sessionCost: Double?

    public init(
        scope: Scope, model: String? = nil, tokens: ChatTokens = ChatTokens(), webSearches: Int = 0,
        cost: Double? = nil, requests: Int? = nil, modelTime: Double? = nil, contextWindow: Int? = nil,
        sessionCost: Double? = nil
    ) {
        self.scope = scope; self.model = model; self.tokens = tokens; self.webSearches = webSearches
        self.cost = cost; self.requests = requests; self.modelTime = modelTime; self.contextWindow = contextWindow
        self.sessionCost = sessionCost
    }
}

public struct ChatTurn: Codable, Equatable, Identifiable, Sendable {
    public enum Outcome: String, Codable, Sendable { case done, stopped, failed }

    public var id: String
    public var item: String?
    public var backend: ChatBackendKind?
    public var model: String?
    public var started: Date
    public var finished: Date?
    public var outcome: Outcome?
    public var tokens = ChatTokens()
    public var authorTokens: ChatTokens?
    public var webSearches = 0
    public var cost: Double?
    public var requests = 0
    public var tools = 0
    public var codexCustomCalls: Int?
    public var codexCompacted: Bool?
    public var reasoningTokens: Int?
    public var modelTime: Double?
    public var context: Int?
    public var contextWindow: Int?
    public var sessionCost: Double?

    public init(
        id: String = UUID().uuidString, item: String?, backend: ChatBackendKind?, model: String?, started: Date
    ) {
        self.id = id; self.item = item; self.backend = backend; self.model = model; self.started = started
    }

    public var estimatedSpeed: Double?
    public var duration: Double? { finished.map { max(0, $0.timeIntervalSince(started)) } }
    public var running: Bool { finished == nil }

    /// A turn can include tool calls and waiting for a person. Only use model time for throughput.
    public var measuredSpeed: Double? {
        guard tokens.output > 0, let modelTime, modelTime.isFinite, modelTime >= 0.05 else { return nil }
        return Double(tokens.output) / modelTime
    }

    public var tokensPerSecond: Double? { measuredSpeed ?? estimatedSpeed }

    mutating func add(_ u: ChatUsage) {
        if let m = u.model { model = m }
        if let w = u.contextWindow { contextWindow = w }
        switch u.scope {
        case .occupancy: context = u.tokens.input
        case .request:
            tokens += u.tokens
            webSearches += u.webSearches
            requests += 1
            if let c = u.cost { cost = (cost ?? 0) + c }
            if let t = u.modelTime { modelTime = (modelTime ?? 0) + t }
            if u.tokens.prompt > 0 { context = u.tokens.prompt }
        case .turn:
            authorTokens = u.authorTokens
            if !u.tokens.isEmpty {
                tokens = u.tokens
                webSearches = u.webSearches
            }
            if let r = u.requests, r > 0 { requests = r }
            if let c = u.cost { cost = c }
            if let t = u.modelTime, t > 0 { modelTime = t }
            if let s = u.sessionCost { sessionCost = s }
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, item, backend, model, started, finished, outcome, tokens, authorTokens, webSearches, cost, requests,
            tools
        case estimatedSpeed, modelTime, context, contextWindow, sessionCost, codexCustomCalls, codexCompacted,
            reasoningTokens
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        item = try c.decodeIfPresent(String.self, forKey: .item)
        backend = try? c.decodeIfPresent(ChatBackendKind.self, forKey: .backend)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        started = try c.decodeIfPresent(Date.self, forKey: .started) ?? Date(timeIntervalSince1970: 0)
        finished = try c.decodeIfPresent(Date.self, forKey: .finished)
        outcome = try? c.decodeIfPresent(Outcome.self, forKey: .outcome)
        authorTokens = try c.decodeIfPresent(ChatTokens.self, forKey: .authorTokens)
        tokens = try c.decodeIfPresent(ChatTokens.self, forKey: .tokens) ?? ChatTokens()
        webSearches = try c.decodeIfPresent(Int.self, forKey: .webSearches) ?? 0
        cost = try c.decodeIfPresent(Double.self, forKey: .cost)
        requests = try c.decodeIfPresent(Int.self, forKey: .requests) ?? 0
        tools = try c.decodeIfPresent(Int.self, forKey: .tools) ?? 0
        codexCompacted = try c.decodeIfPresent(Bool.self, forKey: .codexCompacted)
        codexCustomCalls = try c.decodeIfPresent(Int.self, forKey: .codexCustomCalls)
        reasoningTokens = try c.decodeIfPresent(Int.self, forKey: .reasoningTokens)
        estimatedSpeed = try c.decodeIfPresent(Double.self, forKey: .estimatedSpeed)
        modelTime = try c.decodeIfPresent(Double.self, forKey: .modelTime)
        context = try c.decodeIfPresent(Int.self, forKey: .context)
        contextWindow = try c.decodeIfPresent(Int.self, forKey: .contextWindow)
        sessionCost = try c.decodeIfPresent(Double.self, forKey: .sessionCost)
    }
}

public struct ChatContext: Equatable, Sendable {
    public var used: Int
    public var window: Int?
    public var model: String?

    public var fraction: Double? { window.flatMap { $0 > 0 ? Double(used) / Double($0) : nil } }
}

struct UsageMeter {
    private(set) var model: String?
    private(set) var tokens = ChatTokens()
    private(set) var webSearches = 0
    private(set) var pending = false

    @discardableResult mutating func feed(_ ev: JSONValue) -> Bool {
        switch ev["type"]?.string {
        case "message_start":
            guard let m = ev["message"] else { return false }
            self = UsageMeter()
            model = m["model"]?.string
            if let u = m["usage"] { merge(u) }
            pending = true
            return true
        case "message_delta":
            guard let u = ev["usage"] else { return false }
            merge(u)
            pending = true
            return true
        default:
            return false
        }
    }

    mutating func take(fallbackModel: String?) -> ChatUsage? {
        guard pending else { return nil }
        pending = false
        return ChatUsage(scope: .request, model: model ?? fallbackModel, tokens: tokens, webSearches: webSearches)
    }

    private mutating func merge(_ u: JSONValue) {
        tokens.merge(api: u)
        if let n = u["server_tool_use"]?["web_search_requests"]?.chatCount { webSearches = n }
    }
}
