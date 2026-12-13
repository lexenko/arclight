import Foundation

public struct HermesModelOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var provider: String

    public init(id: String, name: String, provider: String = "") {
        self.id = id; self.name = name; self.provider = provider
    }

    public var shortName: String {
        if let r = name.range(of: " · ") { return String(name[r.upperBound...]) }
        return Self.shortId(id)
    }

    public static func shortId(_ id: String) -> String {
        if let colon = id.lastIndex(of: ":") {
            let tail = String(id[id.index(after: colon)...])
            if !tail.isEmpty, tail != "latest" { return tail }
        }
        if let colon = id.firstIndex(of: ":") {
            let tail = String(id[id.index(after: colon)...])
            if !tail.isEmpty { return tail }
        }
        return id
    }
}

public enum HermesModelCatalog {
    public struct Snapshot: Equatable, Sendable {
        public var current: String?
        public var models: [HermesModelOption]
        public init(current: String? = nil, models: [HermesModelOption] = []) {
            self.current = current; self.models = models
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Snapshot] = [:]

    public static func cached(for executable: URL) -> Snapshot? {
        lock.withLock { cache[executable.path] }
    }

    public static func fetch(executable: URL, force: Bool = false) async -> Snapshot {
        if !force, let hit = cached(for: executable) { return hit }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = CLILocator.searchPath(env["PATH"])
        let transport = ProcessTransport(executable: executable, arguments: ["acp"], environment: env)
        let snap = await probe(transport: transport)
        if !snap.models.isEmpty {
            lock.withLock { cache[executable.path] = snap }
        }
        return snap
    }

    static func probe(transport: MCPTransport) async -> Snapshot {
        let client = HermesChatBackend(
            transport: transport, model: "", effort: .medium,
            projectPath: FileManager.default.temporaryDirectory.path, serverCommand: "", session: nil)
        defer { client.close() }
        return await client.probeModels()
    }

    static func parse(_ modelsObj: JSONValue?) -> Snapshot {
        let current = modelsObj?["currentModelId"]?.string
        let items: [HermesModelOption] = (modelsObj?["availableModels"]?.array ?? []).compactMap { m in
            guard let id = m["modelId"]?.string, !id.isEmpty else { return nil }
            let name = m["name"]?.string ?? id
            let rawDesc = m["description"]?.string ?? ""
            let provider =
                rawDesc
                .replacingOccurrences(of: "Provider: ", with: "")
                .replacingOccurrences(of: " • current", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return HermesModelOption(id: id, name: name, provider: provider)
        }
        return Snapshot(current: current, models: items)
    }
}

public final class HermesChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?
    public private(set) var activeModel: String?

    private let transport: MCPTransport
    let model: String
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String

    private let lock = NSLock()
    private var started = false
    private var initialized = false
    private var closed = false
    private var nextId = 1
    private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var approvalRequests: [String: JSONValue] = [:]

    private var sentSystemPrompt = false
    private var turnHandler: (@Sendable (ChatEvent) -> Void)?
    private var turnParser: HermesUpdateParser?
    private var lastSessionTokens = ChatTokens()

    public convenience init(
        executable: URL, model: String = "", effort: ChatEffort = .medium, projectPath: String, serverCommand: String,
        session: String?
    ) {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = CLILocator.searchPath(env["PATH"])
        let t = ProcessTransport(executable: executable, arguments: ["acp"], environment: env)
        self.init(
            transport: t, model: model, effort: effort, projectPath: projectPath, serverCommand: serverCommand,
            session: session)
    }

    init(
        transport: MCPTransport, model: String = "", effort: ChatEffort = .medium, projectPath: String,
        serverCommand: String, session: String?
    ) {
        self.transport = transport
        self.model = model
        self.effort = effort
        self.projectPath = projectPath
        self.serverCommand = serverCommand
        self.cliSession = session
    }

    deinit { close() }

    public func close() {
        transport.close()
        failAll(ChatAPIError.stream("Hermes Agent stopped"))
    }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let sid = try await ensureSession()
        let sys = sentSystemPrompt ? nil : ChatPrompt.system(instructions: "", projectPath: projectPath)
        let blocks = Self.promptBlocks(text, attachments: attachments, context: context, systemPrompt: sys)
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
        if result["stopReason"]?.string == "cancelled" { throw CancellationError() }
        var finalParser = lock.withLock { turnParser }
        let modelTime = finalParser?.finalizeModelTime() ?? 0
        if let usage = extractTurnUsage(result["usage"], parser: finalParser, modelTime: modelTime) {
            onEvent(.usage(usage))
        }
    }

    private func ensureSession() async throws -> String {
        if let sid = cliSession, initialized { return sid }
        if !started {
            try transport.start(
                onLine: { [weak self] in self?.received($0) },
                onClose: { [weak self] in self?.failAll(ChatAPIError.stream("Hermes Agent stopped")) })
            started = true
        }
        if !initialized {
            _ = try await request(
                "initialize",
                [
                    "protocolVersion": 1,
                    "clientCapabilities": [:],
                    "clientInfo": ["name": "arclight", "version": "1.0"],
                ])
            initialized = true
        }
        let mcpServers: JSONValue = [
            [
                "name": "arclight",
                "command": .string(serverCommand),
                "args": ["mcp", "--project", .string(projectPath), "--chat"],
                "env": [],
            ]
        ]
        let response: JSONValue
        if let existing = cliSession {
            if let resumed = try? await request(
                "session/resume",
                ["sessionId": .string(existing), "cwd": .string(projectPath), "mcpServers": mcpServers])
            {
                response = resumed
                sentSystemPrompt = true
            } else {
                response = try await request(
                    "session/new", ["cwd": .string(projectPath), "mcpServers": mcpServers])
                sentSystemPrompt = false
            }
        } else {
            response = try await request("session/new", ["cwd": .string(projectPath), "mcpServers": mcpServers])
            sentSystemPrompt = false
        }
        let sid = response["sessionId"]?.string ?? cliSession ?? UUID().uuidString.lowercased()
        cliSession = sid
        if let m = response["models"]?["currentModelId"]?.string, !m.isEmpty {
            activeModel = m
        }
        if !model.isEmpty, model != activeModel {
            if (try? await request("session/set_model", ["sessionId": .string(sid), "modelId": .string(model)])) != nil
            {
                activeModel = model
            }
        }
        _ = try? await request(
            "session/set_config_option",
            ["sessionId": .string(sid), "configId": "reasoning_effort", "value": .string(effort.rawValue)])
        return sid
    }

    func probeModels() async -> HermesModelCatalog.Snapshot {
        do {
            try transport.start(
                onLine: { [weak self] in self?.received($0) },
                onClose: { [weak self] in self?.failAll(ChatAPIError.stream("Hermes Agent stopped")) })
            started = true
            _ = try await request(
                "initialize",
                [
                    "protocolVersion": 1,
                    "clientCapabilities": [:],
                    "clientInfo": ["name": "arclight", "version": "1.0"],
                ])
            initialized = true
            let response = try await request("session/new", ["cwd": .string(projectPath), "mcpServers": []])
            return HermesModelCatalog.parse(response["models"])
        } catch {
            return HermesModelCatalog.Snapshot()
        }
    }

    private func prompt(sessionId: String, blocks: [JSONValue]) async throws -> JSONValue {
        try await withTaskCancellationHandler {
            try await request("session/prompt", ["sessionId": .string(sessionId), "prompt": .array(blocks)])
        } onCancel: { [weak self] in
            self?.notify("session/cancel", ["sessionId": .string(sessionId)])
        }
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
        if total.input >= lastSessionTokens.input && total.output >= lastSessionTokens.output {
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

    private func request(_ method: String, _ params: [String: JSONValue]) async throws -> JSONValue {
        let id = lock.withLock { () -> Int in
            nextId += 1
            return nextId - 1
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<JSONValue, Error>) in
                lock.lock()
                if closed {
                    lock.unlock()
                    c.resume(throwing: ChatAPIError.stream("Hermes Agent stopped"))
                    return
                }
                if Task.isCancelled {
                    lock.unlock()
                    c.resume(throwing: CancellationError())
                    return
                }
                pending[id] = c
                lock.unlock()
                write([
                    "jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method),
                    "params": .object(params),
                ])
            }
        } onCancel: {
            lock.lock()
            let c = pending.removeValue(forKey: id)
            lock.unlock()
            c?.resume(throwing: CancellationError())
        }
    }

    private func notify(_ method: String, _ params: [String: JSONValue]) {
        write(["jsonrpc": "2.0", "method": .string(method), "params": .object(params)])
    }

    private func write(_ v: JSONValue) {
        guard let d = try? JSONFormat.wire().encode(v) else { return }
        transport.send(d)
    }

    private func received(_ line: Data) {
        guard let msg = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        let method = msg["method"]?.string
        let id = msg["id"]

        if let method, let id, id != .null {
            handleServerRequest(id: id, method: method, params: msg["params"])
            return
        }

        if let method {
            if method == "session/update", let update = msg["params"]?["update"] {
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
            return
        }

        guard let numId = id?.double else { return }
        let c = lock.withLock { pending.removeValue(forKey: Int(numId)) }
        guard let c else { return }
        if let err = msg["error"] {
            let text = err["message"]?.string ?? "Hermes Agent error"
            c.resume(throwing: ChatAPIError.stream(text))
        } else {
            c.resume(returning: msg["result"] ?? .null)
        }
    }

    private func handleServerRequest(id: JSONValue, method: String, params: JSONValue?) {
        if method == "session/request_permission" {
            permission(id: id, params: params)
            return
        }
        write([
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": -32601, "message": .string("Method not supported: \(method)")],
        ])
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
            write([
                "jsonrpc": "2.0",
                "id": id,
                "result": ["outcome": ["outcome": "selected", "optionId": .string(optionId)]],
            ])
        } else {
            write([
                "jsonrpc": "2.0",
                "id": id,
                "result": ["outcome": ["outcome": "cancelled"]],
            ])
        }
    }

    private func emit(_ e: ChatEvent) {
        let h = lock.withLock { turnHandler }
        h?(e)
    }

    enum PermissionDecision: Equatable { case allow, deny(String), ask }

    static func permissionDecision(title: String, call: JSONValue?, projectPath: String) -> PermissionDecision {
        if isArclightTool(title) { return .allow }
        let kind = call?["kind"]?.string ?? ""
        let toolPaths = paths(in: call)
        let outside = toolPaths.first { !insideProject($0, root: projectPath) }
        if kind == "think" && toolPaths.isEmpty { return .allow }
        if ["read", "search"].contains(kind) { return outside == nil ? .allow : .ask }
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

    private func failAll(_ error: Error) {
        let all: [CheckedContinuation<JSONValue, Error>] = lock.withLock {
            closed = true
            let values = Array(pending.values)
            pending.removeAll()
            approvalRequests.removeAll()
            return values
        }
        for c in all { c.resume(throwing: error) }
    }
}
