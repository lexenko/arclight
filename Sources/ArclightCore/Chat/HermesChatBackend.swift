import Foundation

/// One model exposed by Hermes Agent's ACP `session/new` response.
public struct HermesModelOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var provider: String

    public init(id: String, name: String, provider: String = "") {
        self.id = id; self.name = name; self.provider = provider
    }

    /// Short human-friendly label (e.g. `"qwen4-max"` from `"Alibaba Cloud (Token Plan) · qwen4-max"`).
    public var shortName: String {
        if let r = name.range(of: " · ") { return String(name[r.upperBound...]) }
        return Self.shortId(id)
    }

    /// Strips a leading provider prefix (`"alibaba-token-plan:qwen4-max"` -> `"qwen4-max"`).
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

/// Lists and caches the models configured in the user's Hermes Agent installation (via `hermes acp`).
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

    /// Queries `hermes acp` (`initialize` + `session/new`) for its configured model catalog.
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

/// Runs chat turns through the user's installed Hermes Agent (`hermes acp`) over JSON-RPC 2.0 stdio (ACP),
/// attaching Arclight's MCP server (`arclight mcp --project <path> --chat`) per session. Uses Hermes's own
/// configured provider, model, and credentials (for example Alibaba Token Plan, OpenRouter, etc.).
public final class HermesChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?
    /// The active model reported by Hermes (`models.currentModelId` on `session/new` / `session/resume`).
    public private(set) var activeModel: String?

    private let transport: MCPTransport
    /// Requested Hermes model id (empty: use Hermes's own configured default).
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

    /// True once we have sent Arclight's system instructions on this session (or resumed an existing one).
    private var sentSystemPrompt = false
    /// Active turn's event handler and update parser; nil between turns (and during `session/resume` history replay).
    private var turnHandler: (@Sendable (ChatEvent) -> Void)?
    private var turnParser: HermesUpdateParser?
    /// Running cumulative session tokens from `PromptResponse.usage`, so each turn reports its own delta.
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

    // MARK: ACP session lifecycle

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
        // Switch to the user-selected Hermes model when it differs from the session's default.
        if !model.isEmpty, model != activeModel {
            if (try? await request("session/set_model", ["sessionId": .string(sid), "modelId": .string(model)])) != nil {
                activeModel = model
            }
        }
        // Best-effort reasoning effort: ignore if the configured model/provider doesn't expose it.
        _ = try? await request(
            "session/set_config_option",
            ["sessionId": .string(sid), "configId": "reasoning_effort", "value": .string(effort.rawValue)])
        return sid
    }

    /// Lightweight one-shot handshake + `session/new` (no MCP servers) to inspect available Hermes models.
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

    /// Builds the ACP `prompt` content block array from Arclight's system prompt, editor context, attachments, and text.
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
                if let name = attachments.first(where: { $0.kind == .pdf })?.path {
                    blocks.append([
                        "type": "text",
                        "text": .string("[Attached PDF file at \(name)]"),
                    ])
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

    private func extractTurnUsage(_ usage: JSONValue?, parser: HermesUpdateParser?, modelTime: Double = 0) -> ChatUsage? {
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
        // Hermes reports cumulative session totals in PromptResponse.usage; turn delta is the growth since last turn.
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

    // MARK: JSON-RPC 2.0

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
        let enc = JSONEncoder()
        enc.outputFormatting = [.withoutEscapingSlashes]
        guard let d = try? enc.encode(v) else { return }
        transport.send(d)
    }

    private func received(_ line: Data) {
        guard let msg = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
        let method = msg["method"]?.string
        let id = msg["id"]

        // Server-to-client request (has both `id` and `method`).
        if let method, let id, id != .null {
            handleServerRequest(id: id, method: method, params: msg["params"])
            return
        }

        // Notification (has `method`, no `id`).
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

        // Response to one of our requests.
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

    // MARK: Permissions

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

    /// Arclight's own tools are confined to the project and revertible, reads are harmless; the agent's own
    /// writes and commands ask the user, and anything aimed outside the project is refused outright.
    static func permissionDecision(title: String, call: JSONValue?, projectPath: String) -> PermissionDecision {
        if isArclightTool(title) { return .allow }
        let kind = call?["kind"]?.string ?? ""
        if ["read", "search", "think", "fetch"].contains(kind) { return .allow }
        let name = HermesUpdateParser.toolName(from: title.isEmpty ? "tool" : title)
        for path in paths(in: call) where !insideProject(path, root: projectPath) {
            return .deny("Blocked \(name): \(path) is outside the project.")
        }
        return .ask
    }

    static func isArclightTool(_ title: String) -> Bool {
        title.hasPrefix("mcp__arclight__") || title.hasPrefix("mcp_arclight_")
            || title.hasPrefix("mcp__editor_arclight_")
    }

    static func paths(in call: JSONValue?) -> [String] {
        var out = (call?["locations"]?.array ?? []).compactMap { $0["path"]?.string }
        for key in ["path", "file_path"] {
            if let p = call?["rawInput"]?[key]?.string, !p.isEmpty { out.append(p) }
        }
        return out
    }

    static func insideProject(_ path: String, root: String) -> Bool {
        let base = URL(fileURLWithPath: root).resolvingSymlinksInPath().standardizedFileURL.path
        let url =
            path.hasPrefix("/")
            ? URL(fileURLWithPath: path) : URL(fileURLWithPath: root).appendingPathComponent(path)
        let target = url.resolvingSymlinksInPath().standardizedFileURL.path
        return target == base || target.hasPrefix(base + "/")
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

/// Translates Hermes ACP `session/update` payloads into Arclight `ChatEvent`s.
struct HermesUpdateParser {
    var model: String?
    private(set) var contextWindow: Int?
    private var choices: [String: [String: JSONValue]] = [:]
    private var plans: Set<String> = []
    private var openTools: Set<String> = []
    private var modelPhaseStart: Date?
    private(set) var activeModelTime: Double = 0

    init(model: String? = nil) { self.model = model }

    mutating func beginTurn(now: Date = Date()) {
        modelPhaseStart = now
        activeModelTime = 0
    }

    private mutating func pauseModelTime(now: Date) {
        if let start = modelPhaseStart {
            activeModelTime += max(0, now.timeIntervalSince(start))
            modelPhaseStart = nil
        }
    }

    private mutating func resumeModelTime(now: Date) {
        if modelPhaseStart == nil { modelPhaseStart = now }
    }

    mutating func finalizeModelTime(now: Date = Date()) -> Double {
        pauseModelTime(now: now)
        return activeModelTime
    }

    mutating func feed(_ update: JSONValue, now: Date = Date()) -> [ChatEvent] {
        guard let kind = update["sessionUpdate"]?.string else { return [] }
        switch kind {
        case "agent_message_chunk":
            guard let text = update["content"]?["text"]?.string, !text.isEmpty else { return [] }
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.text(text)]
        case "agent_thought_chunk":
            guard let text = update["content"]?["text"]?.string, !text.isEmpty else { return [] }
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.thinking(text)]
        case "tool_call":
            guard let id = update["toolCallId"]?.string else { return [] }
            let name = Self.toolName(from: update["title"]?.string ?? "tool")
            let rawInput =
                update["rawInput"]?.object
                ?? Self.firstText(update["content"]?.array).flatMap {
                    try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8))
                }?.object
            if name == ChatPlan.toolName {
                plans.insert(id)
                if let rawInput, let p = try? ChatPlan.parse(rawInput) { return [.plan(p)] }
                return []
            }
            if name == ChatChoice.toolName {
                choices[id] = rawInput ?? [:]
                return []
            }
            let wasEmpty = openTools.isEmpty
            openTools.insert(id)
            if wasEmpty { pauseModelTime(now: now) }
            let inputStr: String
            if let rawInput {
                inputStr = ChatPrompt.compact(.object(rawInput))
            } else if let text = Self.firstText(update["content"]?.array) {
                inputStr = text
            } else {
                inputStr = "{}"
            }
            return [.toolStart(id: id, name: name, input: inputStr)]
        case "tool_call_update":
            guard let id = update["toolCallId"]?.string else { return [] }
            let status = update["status"]?.string
            guard status == "completed" || status == "failed" else { return [] }
            let ok = status == "completed"
            if plans.remove(id) != nil { return [] }
            let content = Self.extractContent(update)
            if let input = choices.removeValue(forKey: id) {
                if ok, let c = try? ChatChoice.parse(id: id, input: input) { return [.choice(c)] }
                return [
                    .toolStart(id: id, name: ChatChoice.toolName, input: ChatPrompt.compact(.object(input))),
                    .toolEnd(id: id, ok: false, summary: ChatPrompt.summary(content), image: nil),
                ]
            }
            guard openTools.remove(id) != nil else { return [] }
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [
                .toolEnd(
                    id: id, ok: ok, summary: ChatPrompt.summary(content), image: ChatPrompt.firstImage(content))
            ]
        case "plan":
            let entries = update["entries"]?.array ?? []
            var steps: [ChatPlan.Step] = []
            for (i, e) in entries.enumerated() {
                guard let rawTitle = e["content"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !rawTitle.isEmpty
                else { continue }
                let cancelled = rawTitle.hasPrefix("[cancelled] ")
                let cleanTitle = cancelled ? String(rawTitle.dropFirst("[cancelled] ".count)) : rawTitle
                let title = steps.contains { $0.title == cleanTitle } ? "\(cleanTitle) (\(i + 1))" : cleanTitle
                let st: ChatPlan.Status
                if cancelled {
                    st = .skipped
                } else {
                    switch e["status"]?.string {
                    case "completed": st = .done
                    case "in_progress": st = .active
                    default: st = .pending
                    }
                }
                steps.append(ChatPlan.Step(title: title, status: st))
            }
            guard !steps.isEmpty else { return [] }
            return [.plan(ChatPlan(goal: "Plan", steps: Array(steps.prefix(15))))]
        case "usage_update":
            if let size = update["size"]?.double.map(Int.init), size > 0 {
                contextWindow = size
            }
            if let used = update["used"]?.double.map(Int.init), used > 0 {
                return [
                    .usage(
                        ChatUsage(
                            scope: .request, model: model, tokens: ChatTokens(input: used),
                            contextWindow: contextWindow))
                ]
            }
            return []
        default:
            return []
        }
    }

    /// Extracts the clean tool name from Hermes's `"<tool_name>: <preview>"` title, stripping any `mcp__<server>__`
    /// prefix (including Hermes gateway's per-session `mcp__editor_arclight_<hash>__` prefix).
    static func toolName(from title: String) -> String {
        let base = title.range(of: ": ").map { String(title[..<$0.lowerBound]) } ?? title
        if base.hasPrefix("mcp__") {
            let afterMcp = base.dropFirst("mcp__".count)
            if let sep = afterMcp.range(of: "__") {
                return String(afterMcp[sep.upperBound...])
            }
        }
        if base.hasPrefix("mcp_arclight_") {
            return String(base.dropFirst("mcp_arclight_".count))
        }
        return base
    }

    private static func firstText(_ blocks: [JSONValue]?) -> String? {
        guard let blocks else { return nil }
        for b in blocks {
            if let t = b["content"]?["text"]?.string, !t.isEmpty { return t }
            if let t = b["text"]?.string, !t.isEmpty { return t }
        }
        return nil
    }

    /// Converts ACP `tool_call_update` content/rawOutput into MCP-style content blocks for `ChatPrompt.summary`/`firstImage`.
    private static func extractContent(_ update: JSONValue) -> [JSONValue] {
        var out: [JSONValue] = []
        for item in update["content"]?.array ?? [] {
            let block = item["content"] ?? item
            switch block["type"]?.string {
            case "text":
                if let t = block["text"]?.string { out.append(["type": "text", "text": .string(t)]) }
            case "image":
                if let data = block["data"]?.string {
                    out.append([
                        "type": "image", "data": .string(data),
                        "mimeType": .string(block["mimeType"]?.string ?? "image/png"),
                    ])
                }
            default:
                break
            }
        }
        if out.isEmpty, let raw = update["rawOutput"]?.string, !raw.isEmpty {
            out.append(["type": "text", "text": .string(raw)])
        }
        return out
    }
}
