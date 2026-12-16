import Foundation

public typealias HermesChatBackend = ACPChatBackend

public final class ACPChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?
    public private(set) var activeModel: String?

    private let provider: ACPProvider
    public var fallbackHandoff: String?
    public var disconnected: Bool { rpc.isClosed }
    private let rpc: JSONRPCClient
    let model: String
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String

    private let lock = NSLock()
    private var started = false
    private var initialized = false
    private var approvalRequests: [String: JSONValue] = [:]

    private var sentSystemPrompt = false
    private var turnHandler: (@Sendable (ChatEvent) -> Void)?
    private var turnParser: HermesUpdateParser?
    private var lastSessionTokens = ChatTokens()

    public convenience init(
        executable: URL, model: String = "", effort: ChatEffort = .medium, projectPath: String, serverCommand: String,
        session: String?, provider: ACPProvider = .hermes, priorTokens: ChatTokens = ChatTokens()
    ) {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = CLILocator.searchPath(env["PATH"])
        if provider == .hermes {
            env = EditorToolIsolation.hermesEnvironment(env)
        }
        let t = ProcessTransport(executable: executable, arguments: provider.arguments, environment: env)
        self.init(
            transport: t, model: model, effort: effort, projectPath: projectPath, serverCommand: serverCommand,
            session: session, provider: provider, priorTokens: priorTokens)
    }

    init(
        transport: MCPTransport, model: String = "", effort: ChatEffort = .medium, projectPath: String,
        serverCommand: String, session: String?, provider: ACPProvider = .hermes, priorTokens: ChatTokens = ChatTokens()
    ) {
        self.provider = provider
        self.lastSessionTokens = priorTokens
        self.rpc = JSONRPCClient(
            transport: transport,
            closedError: { ChatAPIError.stream("\(provider.command) stopped") },
            serverError: { ChatAPIError.stream($0) })
        self.model = model
        self.effort = effort
        self.projectPath = projectPath
        self.serverCommand = serverCommand
        self.cliSession = session
        self.rpc.onNotification = { [weak self] method, params in self?.handleNotification(method, params: params) }
        self.rpc.onServerRequest = { [weak self] id, method, params in
            self?.handleServerRequest(id: id, method: method, params: params)
        }
        self.rpc.onClose = { [weak self] in
            self?.lock.withLock { self?.approvalRequests.removeAll() }
        }
    }

    deinit { close() }

    public func close() { rpc.close() }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let sid = try await ensureSession()
        let instructions =
            ChatPrompt.workflowSummary
            + "\nUse Arclight MCP in this project. Never use session_search or scrape chat logs. Use one contact sheet for related visuals."
            + (provider == .hermes ? "\n" + EditorToolIsolation.hermesInstructions : "")
        let sys = sentSystemPrompt ? nil : ChatPrompt.system(instructions: instructions, projectPath: projectPath)
        let notes = [
            !sentSystemPrompt ? fallbackHandoff : nil, context,
            ChatPrompt.modelGuidance(activeModel ?? model, acp: true),
            provider == .hermes ? EditorToolIsolation.hermesReminder : nil,
        ].compactMap { $0 }.joined(separator: "\n")
        let blocks = Self.promptBlocks(text, attachments: attachments, context: notes, systemPrompt: sys)
        var parser = HermesUpdateParser(model: activeModel)
        parser.beginTurn()
        lock.withLock {
            turnHandler = onEvent
            turnParser = parser
        }
        defer {
            lock.withLock {
                turnHandler = nil
                turnParser = nil
                approvalRequests.removeAll()
            }
        }
        let result = try await prompt(sessionId: sid, blocks: blocks)
        sentSystemPrompt = true
        var finalParser = lock.withLock { turnParser }
        let modelTime = finalParser?.finalizeModelTime() ?? 0
        if let usage = extractTurnUsage(result["usage"], parser: finalParser, modelTime: modelTime) {
            onEvent(.usage(usage))
        }
        if result["stopReason"]?.string == "cancelled" { throw CancellationError() }
        try Task.checkCancellation()
    }

    private func startAndInitialize() async throws {
        if !started {
            try rpc.start()
            started = true
        }
        if !initialized {
            _ = try await rpc.request(
                "initialize",
                [
                    "protocolVersion": 1,
                    "clientCapabilities": [:],
                    "clientInfo": ["name": "arclight", "version": "1.0"],
                ])
            initialized = true
        }
    }

    private func ensureSession() async throws -> String {
        if let sid = cliSession, initialized { return sid }
        try await startAndInitialize()
        let mcpServers: JSONValue = [
            [
                "name": "arclight",
                "command": .string(serverCommand),
                "args": ["mcp", "--project", .string(projectPath), "--chat"],
                "env": [],
            ]
        ]
        let response: JSONValue
        if let existing = cliSession,
            let resumed = try? await rpc.request(
                "session/resume",
                ["sessionId": .string(existing), "cwd": .string(projectPath), "mcpServers": mcpServers])
        {
            response = resumed
            sentSystemPrompt = true
        } else {
            sentSystemPrompt = false
            lastSessionTokens = ChatTokens()
            cliSession = nil
            response = try await rpc.request("session/new", ["cwd": .string(projectPath), "mcpServers": mcpServers])
        }
        guard let sid = response["sessionId"]?.string ?? cliSession else {
            throw ChatAPIError.stream("Missing ACP session ID")
        }
        cliSession = sid
        if let m = response["models"]?["currentModelId"]?.string, !m.isEmpty {
            activeModel = m
        }
        if !model.isEmpty, model != activeModel {
            do {
                _ = try await rpc.request("session/set_model", ["sessionId": .string(sid), "modelId": .string(model)])
            } catch {
                try Task.checkCancellation()
                _ = try await rpc.request(
                    "session/set_config_option",
                    [
                        "sessionId": .string(sid), "configId": "model", "value": .string(model),
                    ])
            }
            activeModel = model
        }
        let config = response["configOptions"]?.array?.first { $0["category"]?.string == "thought_level" }
        let effortKey = config?["id"]?.string ?? "reasoning_effort"
        _ = try? await rpc.request(
            "session/set_config_option",
            ["sessionId": .string(sid), "configId": .string(effortKey), "value": .string(effort.rawValue)])
        return sid
    }

    func probeModels() async -> HermesModelCatalog.Snapshot {
        do {
            try await startAndInitialize()
            let response = try await rpc.request("session/new", ["cwd": .string(projectPath), "mcpServers": []])
            return HermesModelCatalog.parse(response["models"])
        } catch {
            return HermesModelCatalog.Snapshot()
        }
    }

    private func prompt(sessionId: String, blocks: [JSONValue]) async throws -> JSONValue {
        try Task.checkCancellation()
        // Keep the pending request alive for final usage and the cancellation acknowledgement.
        return try await rpc.request(
            "session/prompt", ["sessionId": .string(sessionId), "prompt": .array(blocks)],
            cancelSession: sessionId)
    }

    static func promptBlocks(
        _ text: String, attachments: [ChatAttachment], context: String?, systemPrompt: String?
    ) -> [JSONValue] {
        var blocks: [JSONValue] = []
        if let systemPrompt, !systemPrompt.isEmpty {
            blocks.append([
                "type": "text",
                "text": .string("<arclight_instructions>\n\(systemPrompt)\n</arclight_instructions>"),
            ])
        }
        if let context, !context.isEmpty {
            blocks.append(["type": "text", "text": .string(context)])
        }
        var pdfCursor = 0
        for b in ChatAttachment.contentBlocks(attachments) {
            switch b["type"]?.string {
            case "image":
                if let data = b["source"]?["data"]?.string, let mime = b["source"]?["media_type"]?.string {
                    blocks.append(["type": "image", "data": .string(data), "mimeType": .string(mime)])
                }
            case "text":
                if let t = b["text"]?.string {
                    blocks.append(["type": "text", "text": .string(t)])
                }
            case "document":
                let title = b["title"]?.string
                if let idx = attachments[pdfCursor...].firstIndex(where: {
                    $0.kind == .pdf && (title == nil || $0.name == title)
                        && FileManager.default.isReadableFile(atPath: $0.path)
                }) {
                    blocks.append([
                        "type": "text",
                        "text": .string("[Attached PDF file at \(attachments[idx].path)]"),
                    ])
                    pdfCursor = idx + 1
                }
            default:
                break
            }
        }
        if !text.isEmpty || blocks.isEmpty {
            blocks.append(["type": "text", "text": .string(text)])
        }
        return blocks
    }

    private func extractTurnUsage(_ usage: JSONValue?, parser: HermesUpdateParser?, modelTime: Double = 0) -> ChatUsage?
    {
        let model = parser?.model ?? activeModel
        let contextWindow = parser?.contextWindow
        let trackedTime: Double? = modelTime >= 0.05 ? modelTime : nil
        guard let usage, usage.object != nil else {
            guard contextWindow != nil || trackedTime != nil else { return nil }
            return ChatUsage(scope: .turn, model: model, modelTime: trackedTime, contextWindow: contextWindow)
        }
        func int(_ k: String) -> Int { usage[k]?.double.map(Int.init) ?? 0 }
        let total = ChatTokens(
            input: int("inputTokens"),
            output: int("outputTokens"),
            cacheRead: int("cachedReadTokens"),
            cacheWrite: int("cachedWriteTokens"))
        let delta: ChatTokens
        if provider == .hermes, total.input >= lastSessionTokens.input && total.output >= lastSessionTokens.output {
            delta = ChatTokens(
                input: total.input - lastSessionTokens.input,
                output: total.output - lastSessionTokens.output,
                cacheRead: max(0, total.cacheRead - lastSessionTokens.cacheRead),
                cacheWrite: max(0, total.cacheWrite - lastSessionTokens.cacheWrite))
        } else {
            delta = total
        }
        lastSessionTokens = total
        guard !delta.isEmpty || contextWindow != nil else { return nil }
        return ChatUsage(
            scope: .turn, model: model, tokens: delta, modelTime: trackedTime, contextWindow: contextWindow)
    }

    private func handleNotification(_ method: String, params: JSONValue?) {
        guard method == "session/update",
            params?["sessionId"]?.string == nil || params?["sessionId"]?.string == cliSession,
            let update = params?["update"]
        else { return }
        let (events, handler): ([ChatEvent], (@Sendable (ChatEvent) -> Void)?) = lock.withLock {
            guard let h = turnHandler, var p = turnParser else { return ([], nil) }
            let ev = p.feed(update)
            turnParser = p
            return (ev, h)
        }
        if let handler {
            for e in events { handler(e) }
        }
    }

    private func handleServerRequest(id: JSONValue, method: String, params: JSONValue?) {
        if method == "session/request_permission" {
            permission(id: id, params: params)
            return
        }
        rpc.respondError(id: id, code: -32601, message: "Method not supported: \(method)")
    }

    public func resolveApproval(_ id: String, option: String?) {
        let rpcId: JSONValue? = lock.withLock { approvalRequests.removeValue(forKey: id) }
        guard let rpcId else { return }
        respondPermission(rpcId, optionId: option)
    }

    private func permission(id: JSONValue, params: JSONValue?) {
        let options = (params?["options"]?.array ?? []).compactMap { o -> ChatApproval.Option? in
            guard let oid = o["optionId"]?.string else { return nil }
            return ChatApproval.Option(id: oid, name: o["name"]?.string ?? oid, kind: o["kind"]?.string ?? "")
        }
        guard !options.isEmpty else { respondPermission(id, optionId: nil); return }
        let call = params?["toolCall"]
        let title = call?["title"]?.string ?? ""
        switch Self.permissionDecision(title: title, call: call, projectPath: projectPath) {
        case .allow:
            respondPermission(id, optionId: (options.first { $0.allows } ?? options[0]).id)
        case .deny(let why):
            respondPermission(id, optionId: options.first { !$0.allows }?.id)
            emit(.notice(why))
        case .ask:
            let detail = call?["rawInput"]?.object.map { ChatPrompt.compact(.object($0)) } ?? ""
            let approval = ChatApproval(
                id: call?["toolCallId"]?.string ?? UUID().uuidString,
                tool: HermesUpdateParser.toolName(from: title.isEmpty ? "tool" : title),
                detail: String(detail.prefix(600)),
                options: options)
            let handler: (@Sendable (ChatEvent) -> Void)? = lock.withLock {
                guard let h = turnHandler else { return nil }
                approvalRequests[approval.id] = id
                return h
            }
            if let handler { handler(.approval(approval)) } else { respondPermission(id, optionId: nil) }
        }
    }

    private func respondPermission(_ id: JSONValue, optionId: String?) {
        if let optionId {
            rpc.respond(id: id, result: ["outcome": ["outcome": "selected", "optionId": .string(optionId)]])
        } else {
            rpc.respond(id: id, result: ["outcome": ["outcome": "cancelled"]])
        }
    }

    private func emit(_ e: ChatEvent) {
        let h = lock.withLock { turnHandler }
        h?(e)
    }

    enum PermissionDecision: Equatable { case allow, deny(String), ask }

    static func permissionDecision(title: String, call: JSONValue?, projectPath: String) -> PermissionDecision {
        if isArclightTool(title) { return .allow }
        if let blocked = EditorToolIsolation.blockedHermesTool(title: title) {
            return .deny(blocked)
        }
        let kind = call?["kind"]?.string ?? ""
        let toolPaths = paths(in: call)
        let outside = toolPaths.first { !insideProject($0, root: projectPath) }
        if kind == "think" && toolPaths.isEmpty { return .allow }
        if ["read", "search"].contains(kind) {
            if outside != nil { return .ask }
            return EditorToolIsolation.allowsHermesReadTool(title) ? .allow : .ask
        }
        if kind == "fetch" { return .ask }
        let name = HermesUpdateParser.toolName(from: title.isEmpty ? "tool" : title)
        if let bad = outside {
            return .deny("Blocked \(name): \(bad) is outside the project.")
        }
        return .ask
    }

    static func isArclightTool(_ title: String) -> Bool {
        let token = String(title.prefix { !$0.isWhitespace && $0 != ":" })
        let prefixed =
            token.hasPrefix("mcp__arclight__") || token.hasPrefix("mcp_arclight_")
            || token.hasPrefix("mcp__editor_arclight_")
        return prefixed && token.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    static func paths(in call: JSONValue?) -> [String] {
        var out = (call?["locations"]?.array ?? []).compactMap { $0["path"]?.string }.filter { !$0.isEmpty }
        let keys = ["path", "file_path", "filePath", "target", "destination", "src", "dest", "directory", "dir", "cwd"]
        for key in keys {
            if let p = call?["rawInput"]?[key]?.string, !p.isEmpty { out.append(p) }
        }
        return out
    }

    static func insideProject(_ path: String, root: String) -> Bool {
        let expanded = (path as NSString).expandingTildeInPath
        let rootURL = URL(fileURLWithPath: root)
        let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : rootURL.appendingPathComponent(expanded)
        return PathGuard.isInside(url, root: rootURL)
    }
}
