import ArclightCore
import Foundation
import Observation

/// A toolbar catalog lookup must never run a CLI just to display its version.
/// Settings also checks the installed executable, including custom paths.
enum ChatCatalogSource: Equatable, Sendable {
    case acp(ACPProvider, path: String)
    case gateway(baseURL: String?)
    case codex(checkPath: String?)
    case claude(path: String)

    init?(_ connection: BackendConnection, inSettings: Bool) {
        switch connection {
        case .acp(let kind, let path, _):
            guard let provider = kind.acp else { return nil }
            self = .acp(provider, path: path)
        case .gateway(_, let base): self = .gateway(baseURL: base)
        case .codex(let path, _): self = .codex(checkPath: inSettings ? path : nil)
        case .cli(let path, _) where inSettings: self = .claude(path: path)
        default: return nil
        }
    }

    struct Listing: Sendable {
        var found: String?
        var acp = HermesModelCatalog.Snapshot()
        var codex = CodexModelCatalog.Snapshot()
        var gateway = VercelGatewayCatalog.fallbackModels
    }

    func load(force: Bool) async -> Listing {
        func describe(_ url: URL?, version: (URL) -> String?) -> String? {
            url.map { exe in exe.path + (version(exe).map { " · \($0)" } ?? "") }
        }
        switch self {
        case .acp(let provider, let path):
            guard let exe = CLILocator.locate(name: provider.command, custom: path) else { return Listing() }
            let catalog = await HermesModelCatalog.fetch(executable: exe, provider: provider, force: force)
            return Listing(found: exe.path, acp: catalog)
        case .gateway(let base):
            return Listing(gateway: await VercelGatewayCatalog.fetch(baseURL: base, force: force))
        case .codex(let path):
            let exe = path.flatMap { CLILocator.locateCodex(custom: $0) }
            return Listing(found: describe(exe, version: CLILocator.codexVersion), codex: CodexModelCatalog.load())
        case .claude(let path):
            return Listing(found: describe(CLILocator.locate(custom: path), version: CLILocator.version))
        }
    }
}

/// One selection model per visible picker. Model and effort changes leave the
/// command probe alone. A new provider, path or explicit retry supersedes it.
@MainActor @Observable final class ChatModelBrowser {
    let inSettings: Bool
    private(set) var connection: BackendConnection
    private(set) var catalog = ChatCatalogSource.Listing()
    private(set) var loading = false
    @ObservationIgnored private var pending: Task<Void, Never>?

    init(inSettings: Bool, connection: BackendConnection = .current(ChatSettings.backend)) {
        self.inSettings = inSettings
        self.connection = connection
        if case .gateway(_, let base) = connection { catalog.gateway = VercelGatewayCatalog.cached(baseURL: base) }
    }

    deinit { pending?.cancel() }

    var backend: ChatBackendKind {
        switch connection {
        case .acp(let kind, _, _): kind
        case .compatible(let endpoint): endpoint.kind
        case .gateway: .gateway
        case .codex: .codex
        case .cli: .cli
        case .api: .api
        }
    }

    var isEndpoint: Bool {
        if case .compatible = connection { return true }
        return false
    }

    var displayName: String {
        switch connection {
        case .acp(let kind, _, let model):
            let current = catalog.acp.current
            if inSettings {
                if !model.isEmpty { return catalog.acp.models.first { $0.id == model }?.name ?? model }
                return current.map { "\(kind.title) default (\(HermesModelOption.shortId($0)))" }
                    ?? "\(kind.title) default"
            }
            return (model.isEmpty ? current : model).map(HermesModelOption.shortId) ?? kind.title
        case .codex(_, let model):
            if inSettings, model.isEmpty {
                return catalog.codex.current.map { "Codex default (\($0))" } ?? "Codex default"
            }
            let active = model.isEmpty ? (catalog.codex.current ?? "") : model
            return active.isEmpty ? "Codex" : CodexModelCatalog.displayName(for: active, in: catalog.codex)
        case .gateway(let id, _):
            if inSettings { return VercelGatewayCatalog.option(for: id, in: catalog.gateway)?.shortName ?? id }
            return catalog.gateway.first { $0.id == id }?.shortName ?? GatewayModelOption.shortId(id)
        case .compatible(let endpoint): return endpoint.model.isEmpty ? endpoint.kind.title : endpoint.model
        case .api(let model, _), .cli(_, let model): return model.label
        }
    }

    enum Refresh {
        case appear, settingsChanged, reload
    }

    func refresh(_ reason: Refresh) {
        update(.current(ChatSettings.backend), reason: reason) { source, force in
            await source.load(force: force)
        }
    }

    @discardableResult func update(
        _ newConnection: BackendConnection, reason: Refresh,
        load: @escaping @Sendable (ChatCatalogSource, Bool) async -> ChatCatalogSource.Listing
    ) -> Task<Void, Never>? {
        let source = ChatCatalogSource(newConnection, inSettings: inSettings)
        let changed = ChatCatalogSource(connection, inSettings: inSettings) != source
        connection = newConnection
        if changed {
            catalog = .init()
            if case .gateway(let base) = source { catalog.gateway = VercelGatewayCatalog.cached(baseURL: base) }
        } else if reason != .reload {
            if loading { return pending }
            if reason == .settingsChanged && !needsRetry { return nil }
        }
        pending?.cancel()
        pending = nil
        loading = source != nil
        guard let source else { return nil }

        pending = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await load(source, reason == .reload)
            await self?.received(result)
        }
        return pending
    }

    private var needsRetry: Bool {
        guard !inSettings else { return false }
        switch connection {
        case .acp: return catalog.acp.models.isEmpty
        case .gateway: return catalog.gateway.count <= VercelGatewayCatalog.fallbackModels.count
        case .codex: return true
        default: return false
        }
    }

    private func received(_ result: ChatCatalogSource.Listing) {
        // A subprocess may finish even after cancellation. Check on the same
        // actor that starts and replaces requests, immediately before commit.
        guard !Task.isCancelled else { return }
        catalog = result
        loading = false
        pending = nil
    }
}
