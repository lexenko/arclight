import ArclightCore
import CryptoKit
import Foundation

/// Only settings used by the selected provider belong here. Changing another
/// provider's settings should never restart a running conversation.
enum BackendConnection: Equatable {
    case api(model: ChatModel, web: Bool)
    case gateway(model: String, baseURL: String?)
    case compatible(ChatEndpoint)
    case cli(path: String, model: ChatModel)
    case acp(kind: ChatBackendKind, path: String, model: String)
    case codex(path: String, model: String)

    static func current(_ kind: ChatBackendKind) -> Self {
        if let endpoint = ChatSettings.endpoint(kind) { return .compatible(endpoint) }
        switch kind {
        case .api: return .api(model: ChatSettings.model, web: ChatSettings.webSearch)
        case .gateway:
            let id = ChatSettings.gatewayModel
            return .gateway(
                model: id.isEmpty ? ChatSettings.defaultGatewayModel : id,
                baseURL: KeychainStore.vercelGatewayBaseURL())
        case .cli: return .cli(path: ChatSettings.cliPath, model: ChatSettings.model)
        case .codex: return .codex(path: ChatSettings.codexPath, model: ChatSettings.codexModel)
        default: return .acp(kind: kind, path: ChatSettings.acpPath, model: ChatSettings.acpModel)
        }
    }

    var historyDestination: String? {
        switch self {
        case .compatible(let endpoint): endpoint.destinationID
        case .gateway(_, let base):
            ChatEndpoint.destinationID(kind: .gateway, url: VercelGatewayCatalog.messagesEndpoint(baseURL: base))
        case .api, .cli, .acp, .codex: nil
        }
    }

    var key: String? {
        switch self {
        case .api: KeychainStore.chatKey()
        case .gateway: KeychainStore.vercelGatewayKey()
        case .compatible(let endpoint): KeychainStore.endpointKey(endpoint)
        case .cli, .codex, .acp: nil
        }
    }

    var needsModelGuidance: Bool {
        switch self {
        case .gateway, .compatible: true
        default: false
        }
    }

    func displayModel(active: String?) -> String {
        switch self {
        case .api(let model, _), .cli(_, let model): model.rawValue
        case .compatible(let endpoint): endpoint.model
        case .gateway(let model, _): model
        case .acp(let kind, _, let model): model.isEmpty ? active ?? kind.title : model
        case .codex(_, let model): model.isEmpty ? CodexModelCatalog.load().current ?? "codex" : model
        }
    }
}

/// Cache identity excludes the transcript and never stores the raw API key.
struct BackendIdentity: Equatable {
    let connection: BackendConnection
    let effort: ChatEffort
    private let credential: SHA256.Digest?

    init(connection: BackendConnection, effort: ChatEffort, key: String?) {
        self.connection = connection
        self.effort = effort
        credential = key.map { SHA256.hash(data: Data($0.utf8)) }
    }
}

/// Capture settings before starting async work so the turn label and transport agree.
struct BackendSetup {
    let identity: BackendIdentity
    let key: String?
    let history: [JSONValue]
    let session: String?
    let priorSessionTokens: ChatTokens

    var connection: BackendConnection { identity.connection }
    var effort: ChatEffort { identity.effort }

    init(connection: BackendConnection, kind: ChatBackendKind, transcript: ChatTranscript) {
        key = connection.key
        identity = BackendIdentity(connection: connection, effort: ChatSettings.effort, key: key)
        history = transcript.history
        session = transcript.cliSession
        priorSessionTokens =
            session == nil
            ? ChatTokens()
            : transcript.turns.reversed().prefix { $0.backend == kind }.reduce(ChatTokens()) {
                $0 + ($1.authorTokens ?? $1.tokens)
            }
    }
}
