import ArclightCore
import Foundation

extension ChatController {
    @discardableResult
    func noteBackendSwitch() -> BackendConnection {
        let connection = BackendConnection.current(kind)
        let destination = connection.historyDestination
        let changed = !transcript.history.isEmpty && transcript.historyDestination != destination
        transcript.historyDestination = destination
        if changed || (lastKind != nil && lastKind != kind) {
            allowedImages = nil
            transcript.cliSession = nil
            transcript.history = []
            limits = nil
            resetBackend()
            if !transcript.items.isEmpty {
                transcript.items.append(
                    ChatItem(kind: .notice, text: "Switched to \(kind.title). Sharing a summary of this chat."))
            }
        }
        lastKind = kind
        return connection
    }

    func resetBackend() {
        audioChatGrant = nil
        backend?.close()
        backend = nil
        backendConfig = nil
    }

    func makeBackend(_ setup: BackendSetup, server: MCPStdioClient?) async throws -> ChatBackend {
        let path = project.path
        let made: ChatBackend
        func connectedRunner() async throws -> MCPStdioClient {
            let runner: MCPStdioClient
            if let server { runner = server } else { runner = try await toolServer() }
            await MainActor.run { if Task.isCancelled { runner.close() } else { self.tools = runner } }
            try Task.checkCancellation()
            return runner
        }
        switch setup.connection {
        case .api(let model, let web):
            guard let key = setup.key else { throw ChatAPIError.noKey }
            let runner = try await connectedRunner()
            made = APIChatBackend(
                client: MessagesAPIClient(key: key), runner: runner, model: model, effort: setup.effort,
                projectPath: path, history: setup.history, web: web)
        case .gateway(let modelID, let baseURL):
            guard let key = setup.key else { throw ChatAPIError.noKey }
            let runner = try await connectedRunner()
            let catalog = VercelGatewayCatalog.cached(baseURL: baseURL)
            let option = VercelGatewayCatalog.option(for: modelID, in: catalog)
            let client = MessagesAPIClient.vercelGateway(key: key, baseURL: baseURL)
            made = APIChatBackend(
                client: client, runner: runner, gatewayModel: modelID, effort: setup.effort,
                projectPath: path, history: setup.history, option: option)
        case .compatible(let endpoint):
            guard let url = endpoint.url, !endpoint.model.isEmpty else {
                throw ChatAPIError.stream("Set the server and model in Settings ▸ Chat & AI.")
            }
            guard !endpoint.requiresKey || setup.key != nil else { throw ChatAPIError.noKey }
            let runner = try await connectedRunner()
            made = APIChatBackend(
                client: OpenAIChatStream(endpoint: url, key: setup.key ?? ""), runner: runner,
                gatewayModel: endpoint.model, effort: setup.effort, projectPath: path, history: setup.history)
        case .cli(let cliPath, let model):
            guard let exe = CLILocator.locate(custom: cliPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Claude CLI (`claude`). Set its path in Settings ▸ Chat & AI.")
            }
            made = CLIChatBackend(
                executable: exe, model: model, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session)
        case .acp(let kind, let acpPath, let model):
            guard let provider = kind.acp,
                let exe = CLILocator.locate(name: provider.command, custom: acpPath)
            else {
                throw ChatAPIError.stream(
                    "couldn't find \(kind.title). Set its path in Settings ▸ Chat & AI.")
            }
            made = ACPChatBackend(
                executable: exe, model: model, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session, provider: provider, priorTokens: setup.priorSessionTokens)
        case .codex(let codexPath, let model):
            guard let exe = CLILocator.locateCodex(custom: codexPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Codex CLI (`codex`). Set its path in Settings ▸ Chat & AI.")
            }
            made = CodexChatBackend(
                executable: exe, model: model, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session, priorTokens: setup.priorSessionTokens)
        }
        await MainActor.run {
            if Task.isCancelled { made.close(); return }
            resetBackend()
            backend = made
            backendConfig = setup.identity
        }
        return made
    }

    private func toolServer() async throws -> MCPStdioClient {
        let c = MCPStdioClient(
            transport: ProcessTransport(
                executable: URL(fileURLWithPath: MCPSetup.executable),
                arguments: ["mcp", "--project", project.path, "--chat"]))
        try await c.connect(clientName: "arclight-chat", version: ArclightVersion.display)
        return c
    }
}
