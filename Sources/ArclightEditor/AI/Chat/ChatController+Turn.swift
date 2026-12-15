import ArclightCore
import Foundation

extension ChatController {
    func resolve(_ approval: ChatApproval, option: ChatApproval.Option?) {
        guard running, transcript.pendingApproval?.id == approval.id else { return }
        transcript.resolveApproval(approval.id, option: option)
        backend?.resolveApproval(approval.id, option: option?.id)
        revision += 1
        persist()
    }

    func answer(_ choice: ChatChoice, picked: [String], comment: String) {
        guard transcript.pendingChoice?.id == choice.id else { return }
        let a = ChatChoice.Answer(picked: picked, comment: comment)
        if running {
            transcript.answer(choice.id, a)
            transcript.plan?.waiting = false
            pendingChoiceReply = (choice.id, choice.resultText(a))
            revision += 1
            persist()
            return
        }
        noteBackendSwitch()
        transcript.answer(choice.id, a)
        transcript.plan?.waiting = false
        persist()
        run(choice.resultText(a), answering: choice.id)
    }

    func noteBackendSwitch() {
        if let lastKind, lastKind != kind {
            transcript.cliSession = nil
            transcript.history = []
            limits = nil
            backend?.close()
            backend = nil
            backendConfig = ""
            if !transcript.items.isEmpty {
                transcript.items.append(
                    ChatItem(kind: .notice, text: "Switched to \(kind.title). Sharing a summary of this chat."))
            }
        }
        lastKind = kind
    }

    func run(_ text: String, attachments: [ChatAttachment] = [], answering item: String?) {
        guard Pref.chatEnabled else { return }
        running = true
        liveTokensPerSecond = nil
        streamChars = 0
        streamActiveTime = 0
        streamLastTick = Date()
        onChange()
        revision += 1
        let told = aside
        aside = nil
        let style = StyleLibrary.readProject(project)
        let needsHandoff = transcript.cliSession == nil && transcript.history.isEmpty
        let handoff = needsHandoff || kind.acp != nil ? transcript.handoff(excluding: item) : nil
        let context = [
            needsHandoff ? handoff : nil,
            transcript.plan.map { "Plan: \($0.goal.prefix(240)) · Next: \($0.current?.title.prefix(200) ?? "done")" },
            told, note(), ChatPrompt.projectNote(ProjectNotes.read(project)),
            "Arclight motion editor · use project MCP only. Match adjacent cuts. No session_search or chat logs. Get consent for paid fal.ai.",
            style == nil
                ? "Before new artwork, inspect the project and establish its visual style via style_set." : nil,
            ChatPrompt.styleNote(style, project: project, library: style == nil ? StyleLibrary.all() : []),
            ChatPrompt.directionNote(ChatSettings.directionStages),
            ChatPrompt.soundNote(SoundNotes.read(project)),
        ].compactMap { $0 }
            .joined(separator: "\n")
        let key: String? =
            switch kind {
            case .api: KeychainStore.chatKey()
            case .gateway: KeychainStore.vercelGatewayKey()
            case .cli, .hermes, .codex, .antigravity, .opencode, .gemini: nil
            }
        let priorSessionTokens: ChatTokens =
            (transcript.cliSession != nil)
            ? transcript.turns.reversed().prefix { $0.backend == kind }.reduce(ChatTokens()) { $0 + $1.tokens }
            : ChatTokens()
        let setup = Setup(
            kind: kind, model: ChatSettings.model, effort: ChatSettings.effort, cliPath: ChatSettings.cliPath,
            hermesPath: ChatSettings.acpPath, hermesModel: ChatSettings.acpModel,
            gatewayModel: ChatSettings.gatewayModel, codexPath: ChatSettings.codexPath,
            codexModel: ChatSettings.codexModel,
            key: key, history: transcript.history,
            session: transcript.cliSession, priorSessionTokens: priorSessionTokens, web: ChatSettings.webSearch)
        let turnModel: String = {
            if setup.kind.acp != nil {
                if !setup.hermesModel.isEmpty { return setup.hermesModel }
                return (backend as? HermesChatBackend)?.activeModel ?? setup.kind.title
            }
            if setup.kind == .codex {
                if !setup.codexModel.isEmpty { return setup.codexModel }
                return CodexModelCatalog.load().current ?? "codex"
            }
            if setup.kind == .gateway {
                return setup.gatewayModel.isEmpty ? ChatSettings.defaultGatewayModel : setup.gatewayModel
            }
            return setup.model.rawValue
        }()
        transcript.beginTurn(item: item, backend: setup.kind, model: turnModel)
        let reuse = setup.config == backendConfig && (backend as? ACPChatBackend)?.disconnected != true ? backend : nil
        let server = tools
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let b: ChatBackend
                if let reuse { b = reuse } else { b = try await self.make(setup, server: server) }
                try Task.checkCancellation()
                if reuse == nil, !needsHandoff { (b as? ACPChatBackend)?.fallbackHandoff = handoff }
                let inbox = self.inbox
                try await b.send(text, attachments: attachments, context: context) { [weak self] e in
                    if inbox.post(e) { DispatchQueue.main.asyncAfter(deadline: .now() + 1 / 30) { self?.drain() } }
                }
                self.finish(nil)
            } catch {
                self.finish(Task.isCancelled ? CancellationError() : error)
            }
        }
    }

    func stop() {
        guard running else { return }
        stopping = true
        task?.cancel()
        if !(backend is ACPChatBackend) { backend?.close() }
    }

    private func drain() {
        let events = inbox.take()
        guard !events.isEmpty else { return }
        let now = Date()
        var t = transcript
        var l = limits
        let hadOpenToolBefore = t.items.contains { $0.kind == .tool && $0.ok == nil }
        var addedChars = 0
        for e in events {
            if case .limits(let report) = e {
                l = report.merged(onto: l)
            } else {
                switch e {
                case .text(let s), .thinking(let s): addedChars += s.count
                default: break
                }
                t.apply(e, now: now)
            }
        }
        let hasOpenToolAfter = t.items.contains { $0.kind == .tool && $0.ok == nil }
        if let last = streamLastTick, !hadOpenToolBefore {
            streamActiveTime += max(0, now.timeIntervalSince(last))
        }
        streamLastTick = hasOpenToolAfter ? nil : now
        streamChars += addedChars
        if streamActiveTime >= 0.8 && streamChars >= 32 {
            liveTokensPerSecond = (Double(streamChars) / 4.0) / streamActiveTime
        }
        transcript = t
        if l != limits { limits = l }
        revision += 1
        if Date().timeIntervalSince(lastSave) > 4 {
            lastSave = Date()
            persist()
        }
    }

    func replay(_ events: [ChatEvent]) {
        if !running { running = true }
        for e in events { _ = inbox.post(e) }
        drain()
    }

    private func finish(_ error: Error?) {
        DispatchQueue.main.async { [self] in
            drain()
            transcript.endThinking()
            if let i = transcript.turns.indices.last, transcript.turns[i].tokens.output == 0 {
                transcript.turns[i].estimatedSpeed = liveTokensPerSecond
            }
            transcript.endTurn(Self.outcome(error))
            if let b = backend {
                transcript.history = b.history
                transcript.cliSession = b.cliSession
            }
            if let error {
                if let id = transcript.turns.last?.item,
                    transcript.items.contains(where: { $0.id == id && $0.kind == .choice })
                {
                    transcript.clearAnswer(id)
                    transcript.plan?.waiting = true
                }
                let message = String(describing: error).lowercased()
                if ["usage limit", "insufficient_quota", "quota exceeded", "credit balance", "429", "rate limit"]
                    .contains(where: message.contains)
                {
                    limitedBackend = transcript.turns.last?.backend
                }
                backend?.close()
                backend = nil
                backendConfig = ""
            } else if limitedBackend == transcript.turns.last?.backend {
                limitedBackend = nil
            }
            switch error {
            case nil: break
            case is CancellationError: transcript.items.append(ChatItem(kind: .notice, text: "Stopped."))
            case let e as URLError where e.code == .cancelled:
                transcript.items.append(ChatItem(kind: .notice, text: "Stopped."))
            case let e as MCPClientError:
                tools = nil
                backend = nil
                transcript.items.append(ChatItem(kind: .error, text: "\(e). Send again to restart it."))
            case let e?:
                transcript.items.append(ChatItem(kind: .error, text: "\(e)"))
            }
            for i in transcript.items.indices
            where (transcript.items[i].kind == .tool || transcript.items[i].kind == .approval)
                && transcript.items[i].ok == nil
            {
                transcript.items[i].ok = false
            }
            running = false
            stopping = false
            liveTokensPerSecond = nil
            streamLastTick = nil
            task = nil
            revision += 1
            persist()
            let reply = pendingChoiceReply
            pendingChoiceReply = nil
            let flush = flushAfterStop
            flushAfterStop = false
            if let reply {
                if error == nil || flush {
                    noteBackendSwitch()
                    run(reply.text, answering: reply.choiceID)
                    return
                } else {
                    transcript.clearAnswer(reply.choiceID)
                    revision += 1
                    persist()
                }
            }
            if error == nil || flush { sendNextQueued() }
        }
    }

    private static func outcome(_ error: Error?) -> ChatTurn.Outcome {
        switch error {
        case nil: return .done
        case is CancellationError: return .stopped
        case let e as URLError where e.code == .cancelled: return .stopped
        default: return .failed
        }
    }

    private struct Setup {
        var kind: ChatBackendKind
        var model: ChatModel
        var effort: ChatEffort
        var cliPath: String
        var hermesPath: String
        var hermesModel: String
        var gatewayModel: String
        var codexPath: String
        var codexModel: String
        var key: String?
        var history: [JSONValue]
        var session: String?
        var priorSessionTokens: ChatTokens = ChatTokens()
        var web: Bool
        var config: String {
            "\(kind)|\(model)|\(effort)|\(cliPath)|\(hermesPath)|\(hermesModel)|\(gatewayModel)|\(codexPath)|\(codexModel)|\(key?.hashValue ?? 0)|\(web)"
        }
    }

    private func make(_ setup: Setup, server: MCPStdioClient?) async throws -> ChatBackend {
        let path = project.path
        let made: ChatBackend
        switch setup.kind {
        case .api:
            guard let key = setup.key else { throw ChatAPIError.noKey }
            let runner: MCPStdioClient
            if let server { runner = server } else { runner = try await toolServer() }
            await MainActor.run { if Task.isCancelled { runner.close() } else { tools = runner } }
            try Task.checkCancellation()
            made = APIChatBackend(
                client: MessagesAPIClient(key: key), runner: runner, model: setup.model, effort: setup.effort,
                projectPath: path, history: setup.history, web: setup.web)
        case .gateway:
            guard let key = setup.key else { throw ChatAPIError.noKey }
            let runner: MCPStdioClient
            if let server { runner = server } else { runner = try await toolServer() }
            await MainActor.run { if Task.isCancelled { runner.close() } else { tools = runner } }
            try Task.checkCancellation()
            let modelID = setup.gatewayModel.isEmpty ? ChatSettings.defaultGatewayModel : setup.gatewayModel
            let option = VercelGatewayCatalog.option(for: modelID)
            let client = MessagesAPIClient.vercelGateway(key: key, baseURL: KeychainStore.vercelGatewayBaseURL())
            made = APIChatBackend(
                client: client, runner: runner, gatewayModel: modelID, effort: setup.effort,
                projectPath: path, history: setup.history, option: option)
        case .cli:
            guard let exe = CLILocator.locate(custom: setup.cliPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Claude CLI (`claude`). Set its path in Settings ▸ Chat & AI.")
            }
            made = CLIChatBackend(
                executable: exe, model: setup.model, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session)
        case .hermes, .antigravity, .opencode, .gemini:
            guard let provider = setup.kind.acp,
                let exe = CLILocator.locate(name: provider.command, custom: setup.hermesPath)
            else {
                throw ChatAPIError.stream(
                    "couldn't find \(setup.kind.title). Set its path in Settings ▸ Chat & AI.")
            }
            made = ACPChatBackend(
                executable: exe, model: setup.hermesModel, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session, provider: provider, priorTokens: setup.priorSessionTokens)
        case .codex:
            guard let exe = CLILocator.locateCodex(custom: setup.codexPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Codex CLI (`codex`). Set its path in Settings ▸ Chat & AI.")
            }
            made = CodexChatBackend(
                executable: exe, model: setup.codexModel, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session, priorTokens: setup.priorSessionTokens)
        }
        await MainActor.run {
            backend?.close()
            if Task.isCancelled { made.close(); return }
            backend = made
            backendConfig = setup.config
        }
        return made
    }

    private func toolServer() async throws -> MCPStdioClient {
        let c = MCPStdioClient(
            transport: ProcessTransport(
                executable: URL(fileURLWithPath: MCPSetup.executable), arguments: ["mcp", "--project", project.path]))
        try await c.connect(clientName: "arclight-chat", version: ArclightVersion.display)
        return c
    }
}

final class EventInbox: @unchecked Sendable {
    private var events: [ChatEvent] = []
    private let lock = NSLock()

    func post(_ e: ChatEvent) -> Bool {
        lock.withLock {
            events.append(e)
            return events.count == 1
        }
    }

    func take() -> [ChatEvent] {
        lock.withLock {
            defer { events = [] }
            return events
        }
    }
}
