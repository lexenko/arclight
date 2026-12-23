import Foundation
import Security

public enum KeychainStore {
    static let service = "app.arclight.image-providers"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _backend: Backend = SystemKeychain()
    nonisolated(unsafe) private static var cached: [String: String?]?
    nonisolated(unsafe) private static var envCache: [String: (mtime: Date, values: [String: String])] = [:]

    public static var backend: Backend {
        get { lock.withLock { _backend } }
        set {
            lock.withLock {
                _backend = newValue
                cached = nil
            }
        }
    }

    public protocol Backend {
        func contains(_ account: String) -> Bool
        func read(_ account: String) -> String?
        func write(_ account: String, _ value: String?) throws
    }

    private static let falNames = ["ARCLIGHT_FAL_KEY", "FAL_KEY"]

    public static func falKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        key("fal", env: falNames, environment: environment)
    }

    public static func setFalKey(_ key: String?) throws { try set("fal", key) }

    private static func alibabaConfiguration(_ environment: [String: String], _ hermesEnvPath: URL?) -> String? {
        for k in ["ALIBABA_TOKEN_PLAN_API_KEY", "DASHSCOPE_API_KEY"] {
            if let v = environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v }
        }
        return readHermesEnv(key: "ALIBABA_TOKEN_PLAN_API_KEY", path: hermesEnvPath)
    }

    public static func alibabaKey(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        alibabaConfiguration(environment, hermesEnvPath) ?? key("alibaba-token-plan", env: [], environment: environment)
    }

    /// Capability discovery must not request keychain data. A newly built helper may
    /// otherwise block the whole MCP connection on a system prompt during a local edit.
    public static func falConfigured(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        falNames.contains { environment[$0]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            || backend.contains("fal")
    }

    public static func alibabaConfigured(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> Bool {
        alibabaConfiguration(environment, hermesEnvPath) != nil || backend.contains("alibaba-token-plan")
    }

    public static func alibabaBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        if let v = environment["ALIBABA_TOKEN_PLAN_BASE_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
            !v.isEmpty
        {
            return v
        }
        return readHermesEnv(key: "ALIBABA_TOKEN_PLAN_BASE_URL", path: hermesEnvPath)
    }

    private static func readHermesEnv(key name: String, path: URL? = nil) -> String? {
        let url = path ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".hermes/.env")
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let mtime, let hit = lock.withLock({ envCache[url.path] }), hit.mtime == mtime {
            return hit.values[name]
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            lock.withLock { _ = envCache.removeValue(forKey: url.path) }
            return nil
        }
        var values: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let k = String(line[..<eq].trimmingCharacters(in: .whitespaces))
            guard !k.isEmpty else { continue }
            var v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if (v.hasPrefix("\"") && v.hasSuffix("\"")) || (v.hasPrefix("'") && v.hasSuffix("'")), v.count >= 2 {
                v = String(v.dropFirst().dropLast())
            }
            if !v.isEmpty { values[k] = v }
        }
        if let mtime {
            lock.withLock { envCache[url.path] = (mtime, values) }
        }
        return values[name]
    }

    public static func chatKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        key("anthropic", env: ["ARCLIGHT_ANTHROPIC_KEY", "ANTHROPIC_API_KEY"], environment: environment)
    }

    public static func setChatKey(_ key: String?) throws { try set("anthropic", key) }

    public static func vercelGatewayKey(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        if let v = key(
            "vercel-ai-gateway",
            env: ["ARCLIGHT_AI_GATEWAY_KEY", "AI_GATEWAY_API_KEY", "VERCEL_AI_GATEWAY_API_KEY"],
            environment: environment)
        {
            return v
        }
        return readHermesEnv(key: "AI_GATEWAY_API_KEY", path: hermesEnvPath)
    }

    public static func setVercelGatewayKey(_ key: String?) throws { try set("vercel-ai-gateway", key) }

    public static func vercelGatewayBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        if let v = environment["AI_GATEWAY_BASE_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
            return v
        }
        return readHermesEnv(key: "AI_GATEWAY_BASE_URL", path: hermesEnvPath)
    }

    public static func endpointKey(
        _ endpoint: ChatEndpoint, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        guard let account = endpoint.destinationID else { return nil }
        let env =
            endpoint.kind == .openAI ? ["OPENAI_API_KEY"] : endpoint.kind == .openRouter ? ["OPENROUTER_API_KEY"] : []
        return key(account, env: env, environment: environment)
    }

    public static func setEndpointKey(_ value: String?, for endpoint: ChatEndpoint) throws {
        guard let account = endpoint.destinationID else { throw ChatAPIError.stream("Set a valid server URL first") }
        try set(account, value)
    }

    private static func key(_ account: String, env: [String], environment: [String: String]) -> String? {
        for k in env {
            if let v = environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v }
        }
        if let c = lock.withLock({ cached?[account] }) { return c }
        let b = lock.withLock { _backend }
        let v = b.read(account)
        lock.withLock {
            cached = (cached ?? [:]).merging([account: v]) { $1 }
        }
        return v
    }

    private static func set(_ account: String, _ key: String?) throws {
        let k = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = lock.withLock {
            cached = nil
            return _backend
        }
        try b.write(account, k?.isEmpty == false ? k : nil)
    }

    public static func falProvider(models: FalProvider.Models = ImageSettings.models) -> FalProvider? {
        falKey().map { FalProvider(key: $0, models: models) }
    }

    public static func alibabaProvider(model: String = ImageSettings.models.generate) -> AlibabaImageProvider? {
        alibabaKey().map { AlibabaImageProvider(key: $0, model: model, baseURL: alibabaBaseURL()) }
    }

    public static func imageProvider(
        model requestedModel: String? = nil, models: FalProvider.Models = ImageSettings.models
    ) -> ImageProvider? {
        let chosen =
            (requestedModel?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? models.generate
        if chosen == ModelCatalog.codexBuiltin { return nil }
        if ModelCatalog.isAlibabaModel(chosen) {
            return alibabaProvider(model: chosen)
        }
        if chosen == ModelCatalog.auto {
            if let fal = falProvider(models: models) { return fal }
            return alibabaProvider(model: ModelCatalog.defaultAlibabaImage)
        }
        if let fal = falProvider(models: models) { return fal.generating(with: chosen) }
        return nil
    }

    public static var hasAnyImageKey: Bool { alibabaKey() != nil || falKey() != nil }

    public struct SystemKeychain: Backend {
        public init() {}
        public func contains(_ account: String) -> Bool {
            let query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword, kSecAttrService: KeychainStore.service,
                kSecAttrAccount: account, kSecMatchLimit: kSecMatchLimitOne,
            ]
            return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
        }

        public func read(_ account: String) -> String? {
            let q: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword, kSecAttrService: KeychainStore.service,
                kSecAttrAccount: account, kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
            ]
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else {
                return nil
            }
            return String(data: d, encoding: .utf8)
        }

        public func write(_ account: String, _ value: String?) throws {
            let q: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword, kSecAttrService: KeychainStore.service, kSecAttrAccount: account,
            ]
            SecItemDelete(q as CFDictionary)
            guard let value else { return }
            var add = q
            add[kSecValueData] = Data(value.utf8)
            add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            switch account {
            case "fal": add[kSecAttrLabel] = "Arclight image generation (fal)"
            case "alibaba-token-plan": add[kSecAttrLabel] = "Arclight image generation (Alibaba)"
            case "vercel-ai-gateway": add[kSecAttrLabel] = "Arclight chat (Vercel AI Gateway)"
            default: add[kSecAttrLabel] = "Arclight chat (\(account))"
            }
            let st = SecItemAdd(add as CFDictionary, nil)
            guard st == errSecSuccess else {
                throw ImageAIError.failed("couldn't save the key in the Keychain (\(st))")
            }
        }
    }
}
