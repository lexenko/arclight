import Foundation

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

    public init?(
        apiHeaders: [String: String], httpStatus: Int = 200, now: Date = Date(), source: ChatBackendKind = .api
    ) {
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
            source: source, status: httpStatus == 429 ? .rejected : .allowed, windows: windows, observed: now)
    }
}

public enum ChatPricing {
    public struct Price: Codable, Equatable, Hashable, Sendable {
        public var input, output, cacheRead, cacheWrite: Double

        public init(input: Double, output: Double, cacheRead: Double = 0, cacheWrite: Double = 0) {
            self.input = input; self.output = output; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite
        }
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

    public static func cost(_ price: Price, tokens t: ChatTokens, webSearches: Int = 0) -> Double {
        let perToken =
            Double(t.input) * price.input + Double(t.output) * price.output + Double(t.cacheRead) * price.cacheRead
            + Double(t.cacheWrite) * price.cacheWrite
        return perToken / 1_000_000 + Double(webSearches) * webSearch
    }

    public static func cost(_ id: String, tokens t: ChatTokens, webSearches: Int = 0) -> Double? {
        guard let p = price(id, prompt: t.prompt) else { return nil }
        return cost(p, tokens: t, webSearches: webSearches)
    }
}
