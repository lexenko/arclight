import Foundation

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
        func n(_ k: String) -> Int? { u[k]?.double.map { Int($0) } }
        if let v = n("input_tokens") { input = v }
        if let v = n("output_tokens") { output = v }
        if let v = n("cache_read_input_tokens") { cacheRead = v }
        if let v = n("cache_creation_input_tokens") { cacheWrite = v }
    }

    init(cliModelUsage m: JSONValue) {
        func n(_ k: String) -> Int { m[k]?.double.map { Int($0) } ?? 0 }
        self.init(
            input: n("inputTokens"), output: n("outputTokens"), cacheRead: n("cacheReadInputTokens"),
            cacheWrite: n("cacheCreationInputTokens"))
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
        case request
        case turn
    }

    public var scope: Scope
    public var model: String?
    public var tokens: ChatTokens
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
    public var webSearches = 0
    public var cost: Double?
    public var requests = 0
    public var tools = 0
    public var modelTime: Double?
    public var context: Int?
    public var contextWindow: Int?
    public var sessionCost: Double?

    public init(
        id: String = UUID().uuidString, item: String?, backend: ChatBackendKind?, model: String?, started: Date
    ) {
        self.id = id; self.item = item; self.backend = backend; self.model = model; self.started = started
    }

    public var duration: Double? { finished.map { max(0, $0.timeIntervalSince(started)) } }
    public var running: Bool { finished == nil }

    public var tokensPerSecond: Double? {
        guard tokens.output > 0 else { return nil }
        let secs = (modelTime.flatMap { $0 >= 0.05 ? $0 : nil }) ?? duration
        guard let secs, secs >= 0.05 else { return nil }
        return Double(tokens.output) / secs
    }

    mutating func add(_ u: ChatUsage) {
        if let m = u.model { model = m }
        if let w = u.contextWindow { contextWindow = w }
        switch u.scope {
        case .request:
            tokens += u.tokens
            webSearches += u.webSearches
            requests += 1
            if let c = u.cost { cost = (cost ?? 0) + c }
            if let t = u.modelTime { modelTime = (modelTime ?? 0) + t }
            if u.tokens.prompt > 0 { context = u.tokens.prompt }
        case .turn:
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
        case id, item, backend, model, started, finished, outcome, tokens, webSearches, cost, requests, tools
        case modelTime, context, contextWindow, sessionCost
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
        tokens = try c.decodeIfPresent(ChatTokens.self, forKey: .tokens) ?? ChatTokens()
        webSearches = try c.decodeIfPresent(Int.self, forKey: .webSearches) ?? 0
        cost = try c.decodeIfPresent(Double.self, forKey: .cost)
        requests = try c.decodeIfPresent(Int.self, forKey: .requests) ?? 0
        tools = try c.decodeIfPresent(Int.self, forKey: .tools) ?? 0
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

public struct ChatLimits: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case allowed
        case warning = "allowed_warning"
        case rejected
    }

    public struct Window: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var used: Double?
        public var limit: Int?
        public var remaining: Int?
        public var resets: Date?
        public var status: Status?

        public init(
            id: String, used: Double? = nil, limit: Int? = nil, remaining: Int? = nil, resets: Date? = nil,
            status: Status? = nil
        ) {
            self.id = id; self.used = used; self.limit = limit; self.remaining = remaining; self.resets = resets
            self.status = status
        }

        public var label: String {
            switch id {
            case "five_hour": return "5-hour limit"
            case "seven_day": return "Weekly limit"
            case "seven_day_opus": return "Weekly Opus limit"
            case "seven_day_sonnet": return "Weekly Sonnet limit"
            case "seven_day_overage_included": return "Weekly limit (with extra usage)"
            case "overage": return "Extra usage"
            case "requests": return "Requests per minute"
            case "tokens": return "Tokens per minute"
            case "input_tokens": return "Input tokens per minute"
            case "output_tokens": return "Output tokens per minute"
            default: return id.replacingOccurrences(of: "_", with: " ")
            }
        }
    }

    public var source: ChatBackendKind
    public var status: Status?
    public var limiting: String?
    public var usingOverage: Bool?
    public var windows: [Window]
    public var observed: Date

    public init(
        source: ChatBackendKind, status: Status? = nil, limiting: String? = nil, usingOverage: Bool? = nil,
        windows: [Window], observed: Date = Date()
    ) {
        self.source = source; self.status = status; self.limiting = limiting; self.usingOverage = usingOverage
        self.windows = windows; self.observed = observed
    }

    public var headline: Window? {
        windows.first { $0.id == limiting } ?? windows.max { ($0.used ?? -1) < ($1.used ?? -1) }
    }

    public func window(_ id: String) -> Window? { windows.first { $0.id == id } }

    public func merged(onto older: ChatLimits?) -> ChatLimits {
        guard let older, older.source == source else { return self }
        var out = self
        out.windows = older.windows.filter { w in !windows.contains { $0.id == w.id } } + windows
        if out.status == nil { out.status = older.status }
        if out.limiting == nil { out.limiting = older.limiting }
        if out.usingOverage == nil { out.usingOverage = older.usingOverage }
        return out
    }

    init?(cli info: JSONValue, now: Date = Date()) {
        guard info.object != nil else { return nil }
        func date(_ v: JSONValue?) -> Date? {
            guard let s = v?.double, s > 0 else { return nil }
            return Date(timeIntervalSince1970: s > 1e11 ? s / 1000 : s)
        }
        var windows: [Window] = []
        for (id, w) in (info["unifiedWindows"]?.object ?? [:]).sorted(by: { $0.key < $1.key }) {
            windows.append(
                Window(
                    id: id, used: w["utilization"]?.double, resets: date(w["resetsAt"]),
                    status: w["status"]?.string.flatMap(Status.init)))
        }
        let status = info["status"]?.string.flatMap(Status.init)
        let type = info["rateLimitType"]?.string
        if let type, let i = windows.firstIndex(where: { $0.id == type }) {
            if windows[i].used == nil { windows[i].used = info["utilization"]?.double }
            if windows[i].resets == nil { windows[i].resets = date(info["resetsAt"]) }
            if windows[i].status == nil { windows[i].status = status }
        } else if let type {
            windows.append(
                Window(id: type, used: info["utilization"]?.double, resets: date(info["resetsAt"]), status: status))
        }
        if let s = info["overageStatus"]?.string.flatMap(Status.init), !windows.contains(where: { $0.id == "overage" })
        {
            windows.append(Window(id: "overage", resets: date(info["overageResetsAt"]), status: s))
        }
        guard status != nil || !windows.isEmpty else { return nil }
        self.init(
            source: .cli, status: status, limiting: type, usingOverage: info["isUsingOverage"]?.bool,
            windows: windows, observed: now)
    }

    public init?(apiHeaders: [String: String], httpStatus: Int = 200, now: Date = Date()) {
        var h: [String: String] = [:]
        for (k, v) in apiHeaders { h[k.lowercased()] = v }
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var windows: [Window] = []
        for kind in ["requests", "tokens", "input-tokens", "output-tokens"] {
            let p = "anthropic-ratelimit-\(kind)-"
            let limit = h[p + "limit"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            let remaining = h[p + "remaining"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            let resets = h[p + "reset"].flatMap { iso.date(from: $0) ?? fractional.date(from: $0) }
            guard limit != nil || remaining != nil || resets != nil else { continue }
            var used: Double?
            if let limit, let remaining, limit > 0 { used = min(1, max(0, 1 - Double(remaining) / Double(limit))) }
            windows.append(
                Window(
                    id: kind.replacingOccurrences(of: "-", with: "_"), used: used, limit: limit, remaining: remaining,
                    resets: resets))
        }
        guard !windows.isEmpty else { return nil }
        self.init(
            source: .api, status: httpStatus == 429 ? .rejected : .allowed, windows: windows, observed: now)
    }
}

public enum ChatPricing {
    public struct Price: Equatable, Sendable {
        public var input, output, cacheRead, cacheWrite: Double
    }

    public static let webSearch = 0.01

    public static func model(_ id: String) -> ChatModel? {
        ChatModel(rawValue: id) ?? ChatModel.allCases.first { id.hasPrefix($0.rawValue) }
    }

    public static func contextWindow(_ id: String) -> Int? { model(id).map { _ in 1_000_000 } }

    public static func price(_ id: String, prompt: Int = 0) -> Price? {
        switch model(id) {
        case .opus?: return Price(input: 4, output: 20, cacheRead: 0.20, cacheWrite: 5)
        case .sonnet?: return Price(input: 2, output: 10, cacheRead: 0.10, cacheWrite: 2.5)
        case .haiku?:
            return prompt > 100_000
                ? Price(input: 0.50, output: 2.50, cacheRead: 0.05, cacheWrite: 0.625)
                : Price(input: 0.10, output: 0.50, cacheRead: 0.01, cacheWrite: 0.125)
        case nil: return nil
        }
    }

    public static func cost(_ id: String, tokens t: ChatTokens, webSearches: Int = 0) -> Double? {
        guard let p = price(id, prompt: t.prompt) else { return nil }
        let perToken =
            Double(t.input) * p.input + Double(t.output) * p.output + Double(t.cacheRead) * p.cacheRead
            + Double(t.cacheWrite) * p.cacheWrite
        return perToken / 1_000_000 + Double(webSearches) * webSearch
    }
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
        if let n = u["server_tool_use"]?["web_search_requests"]?.double { webSearches = Int(n) }
    }
}
