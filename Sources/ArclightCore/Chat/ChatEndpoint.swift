import CryptoKit
import Foundation

/// A model and server pair. Credentials live separately and are scoped to the exact server path.
public struct ChatEndpoint: Equatable, Sendable {
    public let kind: ChatBackendKind
    public let base: String
    public let model: String
    public let preset: String
    public var requiresKey: Bool { kind == .openAI || kind == .openRouter }
    public var editable: Bool { !requiresKey }

    public init?(kind: ChatBackendKind, base: String = "", model: String = "") {
        self.kind = kind
        switch kind {
        case .openAI: preset = "https://api.openai.com/v1"
        case .openRouter: preset = "https://openrouter.ai/api/v1"
        case .ollama: preset = "http://127.0.0.1:11434/v1"
        case .lmStudio: preset = "http://127.0.0.1:1234/v1"
        case .llamaCpp: preset = "http://127.0.0.1:8080/v1"
        case .compatible: preset = ""
        default: return nil
        }
        let value = base.trimmingCharacters(in: .whitespacesAndNewlines)
        self.base = value.isEmpty || kind == .openAI || kind == .openRouter ? preset : value
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var url: URL? {
        guard var parts = URLComponents(string: base), parts.query == nil,
            let url = parts.url, ProviderHTTP.accepts(url, allowLocalHTTP: true)
        else { return nil }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path.isEmpty { parts.path = "/v1" }
        if !parts.path.hasSuffix("/chat/completions") { parts.path += "/chat/completions" }
        return parts.url
    }

    public var destinationID: String? {
        guard let url else { return nil }
        return Self.destinationID(kind: kind, url: url)
    }

    package static func destinationID(kind: ChatBackendKind, url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return "chat-\(kind.rawValue)-\(digest)"
    }

    public var ready: Bool { url != nil && !model.isEmpty && (!requiresKey || KeychainStore.endpointKey(self) != nil) }

    public func models(key: String?, session: URLSession = .shared) async throws -> [String] {
        guard let url else { throw ChatAPIError.stream("Invalid server URL") }
        var request = URLRequest(
            url: url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("models"),
            timeoutInterval: 15)
        if let key, !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await ProviderHTTP.data(for: request, session: session, allowLocalHTTP: true)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ChatAPIError.stream("Model list unavailable. Check the server and key or enter a model ID.")
        }
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        let ids = json["data"]?.array?.compactMap { $0["id"]?.string }.filter { !$0.isEmpty } ?? []
        guard !ids.isEmpty else {
            throw ChatAPIError.stream("No models found. Load a model on the server or enter its ID.")
        }
        return Set(ids).sorted()
    }
}

extension ChatSettings {
    public static func endpoint(_ kind: ChatBackendKind) -> ChatEndpoint? {
        let settings = read()
        return ChatEndpoint(
            kind: kind, base: settings.chatBases?[kind.rawValue] ?? "", model: settings.chatModels?[kind.rawValue] ?? ""
        )
    }

    public static func saveEndpoint(_ value: ChatEndpoint) {
        guard value.url != nil else { return }
        update { stored in
            var bases = stored.chatBases ?? [:], models = stored.chatModels ?? [:]
            bases[value.kind.rawValue] = value.base
            models[value.kind.rawValue] = value.model
            stored.chatBases = bases
            stored.chatModels = models
        }
    }
}
