import ArclightCore
import Foundation

struct AudioReviewConfig: Sendable {
    static let providerName = "Alibaba Token Plan"
    static let defaultModel = "qwen3.8-omni-flash"
    static let defaultEndpointString = AlibabaImageProvider.defaultBase + "/compatible-mode/v1/chat/completions"

    let key: String
    let endpoint: URL
    let model: String
    let session: URLSession

    func selecting(model: String) -> AudioReviewConfig {
        AudioReviewConfig(key: key, endpoint: endpoint, model: model, session: session)
    }

    static func live(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        hermesEnvPath: URL? = nil,
        enabled: Bool = ImageSettings.enabled,
        session: URLSession = .shared
    ) throws -> AudioReviewConfig {
        let key = KeychainStore.alibabaKey(environment: environment, hermesEnvPath: hermesEnvPath)
        let base = KeychainStore.alibabaBaseURL(environment: environment, hermesEnvPath: hermesEnvPath)
        return try resolve(enabled: enabled, key: key, baseURL: base, model: nil, session: session)
    }

    static func resolve(
        enabled: Bool, key: String?, baseURL: String?, model: String?, session: URLSession = .shared
    ) throws -> AudioReviewConfig {
        guard enabled else {
            throw ToolError("audio_review is off: AI features are disabled in Settings ▸ AI.")
        }
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw ToolError(
                "audio_review needs the existing Alibaba Token Plan key (ALIBABA_TOKEN_PLAN_API_KEY in ~/.hermes/.env or Settings ▸ AI); it fails closed rather than using another provider."
            )
        }
        return AudioReviewConfig(
            key: key, endpoint: try resolveEndpoint(baseURL: baseURL), model: try validateModel(model),
            session: session)
    }

    static func resolveEndpoint(baseURL: String?) throws -> URL {
        let raw = (baseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            guard let url = URL(string: defaultEndpointString) else {
                throw ToolError("audio_review has no Alibaba Token Plan endpoint configured.")
            }
            return url
        }
        guard var parts = URLComponents(string: raw), parts.scheme?.lowercased() == "https",
            let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
            parts.query == nil, parts.fragment == nil
        else {
            throw ToolError(
                "audio_review needs an https Alibaba Token Plan base URL in ALIBABA_TOKEN_PLAN_BASE_URL (or Settings ▸ AI); refusing the configured destination."
            )
        }
        var path = parts.path
        if path == "/" { path = "" }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/chat/completions") {
            // complete OpenAI-compatible endpoint from configuration
        } else if path.isEmpty {
            path = "/compatible-mode/v1/chat/completions"
        } else if let marker = path.range(of: "/compatible-mode/v1") {
            let tail = path[marker.upperBound...]
            guard tail.isEmpty else {
                throw ToolError(
                    "audio_review's configured Alibaba Token Plan base URL has an unsupported path; use .../compatible-mode/v1 or a /chat/completions endpoint."
                )
            }
            path = String(path[..<marker.upperBound]) + "/chat/completions"
        } else {
            throw ToolError(
                "audio_review's configured Alibaba Token Plan base URL has an unsupported path; use .../compatible-mode/v1 or a /chat/completions endpoint."
            )
        }
        parts.path = path
        guard let url = parts.url, url.scheme?.lowercased() == "https", let resolvedHost = url.host,
            !resolvedHost.isEmpty
        else {
            throw ToolError("audio_review's configured Alibaba Token Plan base URL isn't a valid https endpoint.")
        }
        return url
    }

    static func validateModel(_ raw: String?) throws -> String {
        let model = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { return defaultModel }
        guard model.count <= 128,
            model.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil
        else {
            throw ToolError("model '\(model.prefix(80))' isn't a valid audio review model id")
        }
        return model
    }
}

enum AudioReviewRuntime {
    @TaskLocal static var loadConfigOverride: (@Sendable () throws -> AudioReviewConfig)?

    static func withConfig<T>(_ config: AudioReviewConfig, _ body: () throws -> T) rethrows -> T {
        try $loadConfigOverride.withValue({ config }, operation: body)
    }

    static func withConfigFailure<T>(_ message: String, _ body: () throws -> T) rethrows -> T {
        try $loadConfigOverride.withValue({ throw ToolError(message) }, operation: body)
    }
}
