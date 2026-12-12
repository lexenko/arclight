import Foundation
import Security

/// API keys (image providers, the chat model provider), kept in the login Keychain (never in the project or
/// preferences). The editor and the MCP server are the same signed `arclight` binary, so both can read what Settings
/// saved. Keys in the environment win (agents and the CLI on machines without the key saved).
/// The service name predates the chat key and is kept so saved keys still work.
public enum KeychainStore {
    static let service = "app.arclight.image-providers"

    /// Tests swap this for an in-memory store so they never touch the real Keychain.
    nonisolated(unsafe) public static var backend: Backend = SystemKeychain() { didSet { cached = nil } }

    /// The Keychain's answers by account, remembered: the editor asks on every redraw of the AI bar, and a Keychain
    /// lookup costs about a millisecond. The setters refresh them.
    nonisolated(unsafe) private static var cached: [String: String?]?

    public protocol Backend {
        func read(_ account: String) -> String?
        func write(_ account: String, _ value: String?) throws
    }

    public static func falKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        key("fal", env: ["ARCLIGHT_FAL_KEY", "FAL_KEY"], environment: environment)
    }

    /// Saves (or with nil / empty, removes) the fal.ai key.
    public static func setFalKey(_ key: String?) throws { try set("fal", key) }

    /// Alibaba Cloud Token Plan key (for `qwen-image-3.0-pro`, `wan2.7-image`, `wan2.7-image-pro`):
    /// checks env (`ALIBABA_TOKEN_PLAN_API_KEY`), `~/.hermes/.env`, then Keychain so an existing Hermes setup
    /// works without touching the Keychain.
    public static func alibabaKey(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        for k in ["ALIBABA_TOKEN_PLAN_API_KEY", "DASHSCOPE_API_KEY"] {
            if let v = environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v }
        }
        if let v = readHermesEnv(key: "ALIBABA_TOKEN_PLAN_API_KEY", path: hermesEnvPath) {
            return v
        }
        return key("alibaba-token-plan", env: [], environment: environment)
    }

    public static func setAlibabaKey(_ key: String?) throws { try set("alibaba-token-plan", key) }

    public static func alibabaBaseURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil
    ) -> String? {
        if let v = environment["ALIBABA_TOKEN_PLAN_BASE_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
            return v
        }
        return readHermesEnv(key: "ALIBABA_TOKEN_PLAN_BASE_URL", path: hermesEnvPath)
    }

    private static func readHermesEnv(key name: String, path: URL? = nil) -> String? {
        let url = path ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".hermes/.env")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let k = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard k == name else { continue }
            var v = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if (v.hasPrefix("\"") && v.hasSuffix("\"")) || (v.hasPrefix("'") && v.hasSuffix("'")), v.count >= 2 {
                v = String(v.dropFirst().dropLast())
            }
            return v.isEmpty ? nil : v
        }
        return nil
    }

    /// The API key the in-app chat uses (Settings ▸ AI ▸ Chat).
    public static func chatKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        key("anthropic", env: ["ARCLIGHT_ANTHROPIC_KEY", "ANTHROPIC_API_KEY"], environment: environment)
    }

    /// Saves (or with nil / empty, removes) the chat API key.
    public static func setChatKey(_ key: String?) throws { try set("anthropic", key) }

    private static func key(_ account: String, env: [String], environment: [String: String]) -> String? {
        for k in env {
            if let v = environment[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v }
        }
        if let c = cached?[account] { return c }
        let v = backend.read(account)
        cached = (cached ?? [:]).merging([account: v]) { $1 }
        return v
    }

    private static func set(_ account: String, _ key: String?) throws {
        let k = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        cached = nil
        try backend.write(account, k?.isEmpty == false ? k : nil)
    }

    /// The fal provider when a key is available.
    public static func falProvider(models: FalProvider.Models = ImageSettings.models) -> FalProvider? {
        falKey().map { FalProvider(key: $0, models: models) }
    }

    /// The Alibaba Token Plan image provider when a key is available (from env, Keychain, or `~/.hermes/.env`).
    public static func alibabaProvider(model: String = ImageSettings.models.generate) -> AlibabaImageProvider? {
        alibabaKey().map { AlibabaImageProvider(key: $0, model: model, baseURL: alibabaBaseURL()) }
    }

    /// Resolves the right image generation provider for `requestedModel` (or `ImageSettings.models.generate`):
    /// Alibaba Token Plan when an Alibaba model is chosen or when only Alibaba is configured; otherwise fal.ai.
    public static func imageProvider(
        model requestedModel: String? = nil, models: FalProvider.Models = ImageSettings.models
    ) -> ImageProvider? {
        let chosen = (requestedModel?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? models.generate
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

    /// True when at least one image generation provider (Alibaba Token Plan or fal.ai) has credentials.
    /// Checks Alibaba first so Hermes/Token Plan users don't trigger a Keychain prompt for fal.
    public static var hasAnyImageKey: Bool { alibabaKey() != nil || falKey() != nil }

    public struct SystemKeychain: Backend {
        public init() {}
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
            add[kSecAttrLabel] = account == "fal" ? "Arclight image generation (fal)" : "Arclight chat (\(account))"
            let st = SecItemAdd(add as CFDictionary, nil)
            guard st == errSecSuccess else {
                throw ImageAIError.failed("couldn't save the key in the Keychain (\(st))")
            }
        }
    }
}
