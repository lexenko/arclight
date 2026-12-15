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

    var store: ProjectStore?
    private var _renderer: Renderer?
    var imageProviderOverride: ImageProvider?
    var assetLibraryOverride: AssetLibrary?
    var soundLibraryOverride: SoundLibrary?
    var audioProviderOverride: AudioProvider?
    var transcriptProviderOverride: TranscriptProvider?
    var soundBriefed = false
    var tools: [Tool] = []
    let out = FileHandle.standardOutput
    var presence = AgentPresence(pid: getpid())
    var publishesPresence = false
    var signalSources: [DispatchSourceSignal] = []
    var lastCallFailed = false

    let chat: Bool
    let nativeImageGen: Bool

    public init(projectPath: String?, chat: Bool = false, nativeImageGen: Bool = false) {
        self.chat = chat
        self.nativeImageGen = nativeImageGen
        if let p = projectPath { store = try? ProjectStore(url: URL(expandingPath: p)) }
        tools =
            makeTools() + libraryTools() + themeTools() + styleTools()
            + (chat ? [chatChoiceTool(), chatPlanTool()] : [])
        if chat { tools.removeAll { $0.name == "project_create" || $0.name == "project_open" } }
    }

    var hasNativeImageGen: Bool {
        nativeImageGen || (presence.client?.lowercased().contains("codex") == true)
    }

    func requirePaidConfirmation(
        tool: String, detail: String, args: [String: JSONValue], allowNativeImageHint: Bool = false
    ) throws {
        guard chat, ImageSettings.confirmPaidGeneration, args["confirm_paid"]?.bool != true else { return }
        if allowNativeImageHint, hasNativeImageGen {
            throw ToolError(
                "Paid fal.ai generation (\(detail)) requires user confirmation. You have Codex's built-in image_gen tool included in the user's subscription (supports reference images & transparent backgrounds) — use it instead and import the result with asset_write or asset_import. Only retry \(tool) with confirm_paid:true after the user explicitly approves paying via fal.ai."
            )
        }
        throw ToolError(
            "Paid fal.ai tool '\(tool)' (\(detail)) requires user confirmation before billing. Ask the user in chat first, then retry with confirm_paid:true (or they can turn off 'Ask before paid fal.ai generation' in Settings ▸ AI)."
        )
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

    public func run() {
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
                "instructions": .string(Guide.instructions),
            ])
        case "ping":
            reply([:])
        case "tools/list":
            reply([
                "tools": .array(
                    tools.map {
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
            guard let tool = tools.first(where: { $0.name == name }) else {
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
