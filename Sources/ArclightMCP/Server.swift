import ArclightCore
import Foundation

public final class MCPServer {
    struct Tool {
        let name: String
        let description: String
        let schema: JSONValue
        var readOnly = false
        let run: ([String: JSONValue]) throws -> [JSONValue]
    }

    var store: ProjectStore? {
        didSet {
            if oldValue?.url != store?.url {
                direction = StudioDirection()
                soundBriefed = false
            }
        }
    }
    private var _renderer: Renderer?
    var imageProviderOverride: ImageProvider?
    var assetLibraryOverride: AssetLibrary?
    var soundLibraryOverride: SoundLibrary?
    var audioProviderOverride: AudioProvider?
    var transcriptProviderOverride: TranscriptProvider?
    var pageAppearance: (project: URL, summary: String)?
    var soundBriefed = false
    var direction = StudioDirection()
    var lastBed: BedMeasurement?
    let listeningConnection = UUID()
    let audioAuthor = ProcessInfo.processInfo.environment["ARCLIGHT_AUDIO_AUTHOR"].flatMap(UUID.init(uuidString:))
    // Only full-scene-mix excerpts returned in this connection. The client
    // may still be unable to play them. Never treat this as a quality verdict.
    var lastMixAudition: (project: URL, scene: String, rev: Int, ranges: String, withPicture: Bool)?
    var draftReviews: [String: DraftReview] = [:]
    var reviewedScenes: Set<String> = []
    // Only edits made by this chat. A handful of region previews cannot verify a cut.
    var pendingCutReviews: [String: Int] = [:]
    var tools: [Tool] = []
    let out = FileHandle.standardOutput
    var presence = AgentPresence(pid: getpid())
    var publishesPresence = false
    var signalSources: [DispatchSourceSignal] = []
    var lastCallFailed = false

    let chat: Bool
    let nativeImageGen: Bool

    public init(projectPath: String?, chat: Bool = false, nativeImageGen: Bool = false, audioInput: Bool = false) {
        self.chat = chat
        self.nativeImageGen = nativeImageGen
        if let p = projectPath { store = try? ProjectStore(url: URL(expandingPath: p)) }
        tools =
            makeTools() + libraryTools() + themeTools() + styleTools()
            + (chat ? [chatChoiceTool(), chatPlanTool()] : [])
        if !audioInput { tools.removeAll { $0.name == "audio_listen" } }
        if chat { tools.removeAll { $0.name == "project_create" || $0.name == "project_open" } }
    }

    var hasNativeImageGen: Bool {
        nativeImageGen || (presence.client?.lowercased().contains("codex") == true)
    }

    var authorization = AuthorizationPolicy()

    func authorized<T>(_ provider: T, operation: String, detail context: String? = nil) throws -> T {
        guard var fal = provider as? FalProvider else { return provider }
        guard let project = store?.url.lastPathComponent else {
            throw ToolError("Open a project before requesting paid generation.")
        }
        let policy = authorization
        fal.authorizeSubmission = { model in
            let base =
                ModelCatalog.entry(model).map { "\($0.label), \($0.priceNote)" }
                ?? AudioCatalog.entry(model).map { "\($0.label), \($0.note)" }
                ?? "\(model) · Price unavailable"
            let detail = context.map { "\($0) · \(base)" } ?? base
            try policy.authorize(.init(capability: .paid, operation: operation, detail: detail, project: project))
        }
        guard let secured = fal as? T else { throw ToolError("Could not configure paid approval.") }
        return secured
    }

    func renderer() throws -> Renderer {
        if let r = _renderer { return r }
        let r = try Renderer()
        _renderer = r
        return r
    }

    func requireStore() throws -> ProjectStore {
        guard let s = store else { throw ToolError("no project open — call project_open or project_create first") }
        try s.reload()
        return s
    }

    public func run(nonInteractive: Bool = false) {
        // Only the launching process chooses this. Tool arguments cannot grant permission.
        if nonInteractive {
            authorization = AuthorizationPolicy()
        } else {
            authorization = chat ? store.map { .editor($0.url) } ?? .interactive : .interactive
        }
        if ProcessInfo.processInfo.environment["ARCLIGHT_CONNECTION_CHECK"] != "1" { startPresence() }
        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            handle(line)
        }
        Presence.remove(pid: presence.pid)
    }

    func handle(_ line: String) {
        guard let msg = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)), let m = msg.object else {
            send(["jsonrpc": "2.0", "id": .null, "error": ["code": -32700, "message": "parse error"]])
            return
        }
        let id = m["id"]
        let method = m["method"]?.string ?? ""
        let params = m["params"]?.object ?? [:]
        guard let id else { return }

        func reply(_ result: JSONValue) { send(["jsonrpc": "2.0", "id": id, "result": result]) }
        func error(_ code: Int, _ msg: String) {
            send(["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(code)), "message": .string(msg)]])
        }

        switch method {
        case "initialize":
            if chat && store == nil {
                error(-32603, "Arclight could not open the chat project. Check its location and permissions.")
                return
            }
            if let info = params["clientInfo"]?.object {
                presence.client = info["name"]?.string
                presence.clientVersion = info["version"]?.string
                publishPresence()
            }
            reply([
                "protocolVersion": params["protocolVersion"] ?? "2025-06-18",
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "arclight", "version": .string(ArclightVersion.display)],
                "instructions": .string(chat ? Guide.chatInstructions : Guide.externalInstructions),
            ])
        case "ping":
            reply([:])
        case "tools/list":
            reply([
                "tools": .array(
                    advertisedTools().map {
                        [
                            "name": .string($0.name),
                            "description": .string($0.description),
                            "inputSchema": $0.schema,
                            "annotations": [
                                "readOnlyHint": .bool($0.readOnly),
                                "destructiveHint": .bool(!chat && !$0.readOnly),
                                "openWorldHint": .bool(false),
                            ],
                        ]
                    })
            ])
        case "tools/call":
            let name = params["name"]?.string ?? ""
            let available = name == "workspace_tool" ? advertisedTools() : tools
            guard let tool = available.first(where: { $0.name == name }) else {
                error(-32602, "unknown tool '\(name)'"); return
            }
            let args = params["arguments"]?.object ?? [:]
            let sceneId = MCPServer.sceneArg(name, args)
            try? store?.reload()
            let before = sceneId.flatMap { store?.scenes[$0] }
            presence.begin(name, writes: !tool.readOnly)
            publishPresence()
            var wrote = false
            do {
                var content = try tool.run(args)
                if !soundBriefed, MCPServer.soundTools.contains(name) {
                    soundBriefed = true
                    content.append(["type": "text", "text": .string(soundBrief())])
                }
                wrote = log(name, args, sceneId: sceneId, before: before, error: nil)
                if chat || wrote,
                    let note = direction.reminder(
                        after: name, args: args,
                        scene: wrote && store?.project.workspace != "thumbnail"
                            ? sceneId.flatMap { store?.scenes[$0] } : nil,
                        before: before, canListen: tools.contains { $0.name == "audio_listen" },
                        now: ProcessInfo.processInfo.systemUptime)
                {
                    content += text(note)
                }
                reply(["content": .array(content)])
            } catch let e {
                wrote = log(name, args, sceneId: sceneId, before: before, error: "\(e)")
                reply(["content": [["type": "text", "text": .string("\(e)")]], "isError": true])
            }
            presence.end(
                summary: MCPServer.describe(name, args), wrote: wrote, ok: !lastCallFailed,
                project: store.map { Presence.key($0.url) })
            publishPresence()
        default:
            error(-32601, "method not found: \(method)")
        }
    }

    func send(_ v: JSONValue) {
        guard var data = try? JSONFormat.wire().encode(v) else { return }
        data.append(0x0A)
        out.write(data)
    }
}
