import Foundation

public struct GatewayModelOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var provider: String
    public var contextWindow: Int?
    public var maxTokens: Int?
    public var supportsReasoning: Bool
    public var supportsEffort: Bool
    public var supportsExplicitCaching: Bool
    public var price: ChatPricing.Price?

    public init(
        id: String, name: String, provider: String = "", contextWindow: Int? = nil, maxTokens: Int? = nil,
        supportsReasoning: Bool = false, supportsEffort: Bool = false, supportsExplicitCaching: Bool = false,
        price: ChatPricing.Price? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.contextWindow = contextWindow
        self.maxTokens = maxTokens
        self.supportsReasoning = supportsReasoning
        self.supportsEffort = supportsEffort
        self.supportsExplicitCaching = supportsExplicitCaching
        self.price = price
    }

    public var shortName: String { name.isEmpty ? Self.shortId(id) : name }

    public static func shortId(_ id: String) -> String {
        if let slash = id.firstIndex(of: "/") {
            let tail = String(id[id.index(after: slash)...])
            if !tail.isEmpty { return tail }
        }
        return id
    }
}

public enum VercelGatewayCatalog {
    public static let defaultBase = "https://ai-gateway.vercel.sh"

    private static let featuredProviders = ["Anthropic", "OpenAI", "Google", "DeepSeek", "Alibaba", "xAI"]

    public static let fallbackModels: [GatewayModelOption] = [
        GatewayModelOption(
            id: "anthropic/claude-opus-5.5", name: "Claude Opus 5.5", provider: "Anthropic",
            contextWindow: 1_000_000, maxTokens: 128_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: true, price: ChatPricing.Price(input: 4, output: 20, cacheRead: 0.2, cacheWrite: 5)
        ),
        GatewayModelOption(
            id: "anthropic/claude-sonnet-5.5", name: "Claude Sonnet 5.5", provider: "Anthropic",
            contextWindow: 1_000_000, maxTokens: 128_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: true,
            price: ChatPricing.Price(input: 2, output: 10, cacheRead: 0.1, cacheWrite: 2.5)),
        GatewayModelOption(
            id: "anthropic/claude-haiku-5.5", name: "Claude Haiku 5.5", provider: "Anthropic",
            contextWindow: 1_000_000, maxTokens: 128_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: true,
            price: ChatPricing.Price(input: 0.1, output: 0.5, cacheRead: 0.01, cacheWrite: 0.125)),
        GatewayModelOption(
            id: "anthropic/claude-sonnet-4.6", name: "Claude Sonnet 4.6", provider: "Anthropic",
            contextWindow: 1_000_000, maxTokens: 128_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: true,
            price: ChatPricing.Price(input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75)),
        GatewayModelOption(
            id: "openai/gpt-5.4", name: "GPT-5.4", provider: "OpenAI",
            contextWindow: 1_050_000, maxTokens: 128_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: false, price: ChatPricing.Price(input: 2.5, output: 15, cacheRead: 0.25)),
        GatewayModelOption(
            id: "google/gemini-2.5-pro", name: "Gemini 2.5 Pro", provider: "Google",
            contextWindow: 1_048_576, maxTokens: 65_535, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: false, price: ChatPricing.Price(input: 1.25, output: 10, cacheRead: 0.125)),
        GatewayModelOption(
            id: "deepseek/deepseek-v3.2", name: "DeepSeek V3.2", provider: "DeepSeek",
            contextWindow: 128_000, maxTokens: 8_000, supportsReasoning: false, supportsEffort: true,
            supportsExplicitCaching: false, price: ChatPricing.Price(input: 0.62, output: 1.85)),
        GatewayModelOption(
            id: "alibaba/qwen3.5-flash", name: "Qwen 3.5 Flash", provider: "Alibaba",
            contextWindow: 1_000_000, maxTokens: 64_000, supportsReasoning: true, supportsEffort: true,
            supportsExplicitCaching: true,
            price: ChatPricing.Price(input: 0.1, output: 0.4, cacheRead: 0.01, cacheWrite: 0.125)),
    ]

    private static let cache = ModelCatalogCache<URL, [GatewayModelOption]>()

    public static func cached() -> [GatewayModelOption] {
        cache.latest() ?? fallbackModels
    }

    package static func cached(baseURL: String?) -> [GatewayModelOption] {
        let source = modelsEndpoint(baseURL: baseURL)
        return cache.latest { $0 == source } ?? fallbackModels
    }

    public static func option(for id: String) -> GatewayModelOption? {
        option(for: id, in: cached())
    }

    package static func option(for id: String, in models: [GatewayModelOption]) -> GatewayModelOption? {
        models.first { $0.id == id } ?? fallbackModels.first { $0.id == id }
    }

    public static func messagesEndpoint(baseURL: String?) -> URL {
        endpoint(baseURL: baseURL, path: "/v1/messages")
    }

    public static func modelsEndpoint(baseURL: String?) -> URL {
        endpoint(baseURL: baseURL, path: "/v1/models")
    }

    private static func endpoint(baseURL: String?, path: String) -> URL {
        let fallback = URL(string: defaultBase + path)!
        let raw = (baseURL ?? defaultBase).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return fallback }
        var base = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if base.hasSuffix("/v1/messages") {
            base = String(base.dropLast("/v1/messages".count))
        } else if base.hasSuffix("/v1/models") {
            base = String(base.dropLast("/v1/models".count))
        } else if base.hasSuffix("/v1") {
            base = String(base.dropLast("/v1".count))
        }
        guard let candidate = URL(string: base + path),
            candidate.scheme?.lowercased() == "https",
            let host = candidate.host, !host.isEmpty
        else { return fallback }
        return candidate
    }

    public static func fetch(
        baseURL: String? = nil, force: Bool = false, session: URLSession = .shared
    ) async -> [GatewayModelOption] {
        await fetch(from: modelsEndpoint(baseURL: baseURL), force: force, session: session, cache: cache)
    }

    static func fetch(
        from source: URL, force: Bool, session: URLSession, cache: ModelCatalogCache<URL, [GatewayModelOption]>
    ) async -> [GatewayModelOption] {
        let result = await cache.fetch(from: source, force: force, usable: { !$0.isEmpty }) {
            var req = URLRequest(url: source)
            req.timeoutInterval = 10
            guard let (data, resp) = try? await session.data(for: req),
                let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { return [] }
            return parse(data)
        }
        if !result.isEmpty { return result }
        return cache.latest { $0 == source } ?? fallbackModels
    }

    public static func parse(_ data: Data) -> [GatewayModelOption] {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data),
            let items = root["data"]?.array
        else { return [] }
        let options = items.compactMap(parseItem)
        return options.sorted(by: sortOptions)
    }

    private static func parseItem(_ v: JSONValue) -> GatewayModelOption? {
        guard v["type"]?.string == "language",
            let id = v["id"]?.string, !id.isEmpty, !id.hasSuffix("-batch")
        else { return nil }
        let tags = Set((v["tags"]?.array ?? []).compactMap(\.string))
        guard tags.contains("tool-use") else { return nil }
        let name = v["name"]?.string ?? GatewayModelOption.shortId(id)
        let provider = providerLabel(v["owned_by"]?.string ?? "")
        let reasoningOpts = v["reasoning_options"]?.array ?? []
        let hasEffort = reasoningOpts.contains { $0["type"]?.string == "effort" }
        let ctx = v["context_window"]?.chatCount.flatMap { $0 > 0 ? $0 : nil }
        let maxTok = v["max_tokens"]?.chatCount.flatMap { $0 > 0 ? $0 : nil }
        return GatewayModelOption(
            id: id, name: name, provider: provider, contextWindow: ctx, maxTokens: maxTok,
            supportsReasoning: tags.contains("reasoning"), supportsEffort: hasEffort,
            supportsExplicitCaching: tags.contains("explicit-caching"), price: parsePrice(v["pricing"]))
    }

    private static func parsePrice(_ pricing: JSONValue?) -> ChatPricing.Price? {
        func num(_ key: String) -> Double? {
            guard let val = pricing?[key] else { return nil }
            if let s = val.string, let d = Double(s) { return d }
            return val.double
        }
        func perMillion(_ x: Double) -> Double { (x * 1_000_000 * 10_000).rounded() / 10_000 }
        guard let inp = num("input"), let out = num("output") else { return nil }
        return ChatPricing.Price(
            input: perMillion(inp), output: perMillion(out),
            cacheRead: perMillion(num("input_cache_read") ?? 0),
            cacheWrite: perMillion(num("input_cache_write") ?? 0))
    }

    private static func providerLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "anthropic": return "Anthropic"
        case "openai": return "OpenAI"
        case "google": return "Google"
        case "alibaba": return "Alibaba"
        case "deepseek": return "DeepSeek"
        case "xai", "spacexai": return "xAI"
        case "moonshotai": return "Moonshot"
        case "zai": return "Z.AI"
        case "": return "Other"
        default: return raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }

    private static func sortOptions(_ a: GatewayModelOption, _ b: GatewayModelOption) -> Bool {
        let ia = featuredProviders.firstIndex(of: a.provider) ?? Int.max
        let ib = featuredProviders.firstIndex(of: b.provider) ?? Int.max
        if ia != ib { return ia < ib }
        if a.provider != b.provider { return a.provider < b.provider }
        return a.shortName.localizedCaseInsensitiveCompare(b.shortName) == .orderedAscending
    }
}
