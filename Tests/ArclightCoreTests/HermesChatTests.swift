import Foundation
import Testing

@testable import ArclightCore

@Suite struct HermesChatTests {
    /// In-memory ACP transport that lets tests script Hermes ACP responses, notifications, and server requests.
    final class FakeACPTransport: MCPTransport, @unchecked Sendable {
        private var onLine: (@Sendable (Data) -> Void)?
        private var onClose: (@Sendable () -> Void)?
        private let lock = NSLock()
        private(set) var sent: [JSONValue] = []
        var onSend: ((JSONValue, FakeACPTransport) -> Void)?

        func start(onLine: @escaping @Sendable (Data) -> Void, onClose: @escaping @Sendable () -> Void) throws {
            lock.withLock {
                self.onLine = onLine
                self.onClose = onClose
            }
        }

        func send(_ line: Data) {
            guard let msg = try? JSONDecoder().decode(JSONValue.self, from: line) else { return }
            lock.withLock { sent.append(msg) }
            onSend?(msg, self)
        }

        var sentMessages: [JSONValue] { lock.withLock { sent } }

        func push(_ v: JSONValue) {
            let enc = JSONEncoder()
            enc.outputFormatting = [.withoutEscapingSlashes]
            guard let d = try? enc.encode(v) else { return }
            let cb = lock.withLock { onLine }
            cb?(d)
        }

        func close() {
            let cb = lock.withLock { onClose }
            cb?()
        }
    }

    @Test func hermesUpdateParserTranslatesThoughtsTextToolsChoicesPlansAndUsage() {
        var p = HermesUpdateParser(model: "deepseek-v4.1-flash-1017")
        #expect(HermesUpdateParser.toolName(from: "mcp__arclight__scene_get: main") == "scene_get")
        #expect(HermesUpdateParser.toolName(from: "mcp__editor_arclight_a1b2c3d4__ask_choice: brief") == "ask_choice")
        #expect(HermesUpdateParser.toolName(from: "mcp__editor_arclight_a1b2c3d4__update_plan") == "update_plan")
        #expect(HermesUpdateParser.toolName(from: "mcp_arclight_scene_apply") == "scene_apply")
        #expect(HermesUpdateParser.toolName(from: "web_search: cats") == "web_search")

        let thought: JSONValue = [
            "sessionUpdate": "agent_thought_chunk",
            "content": ["type": "text", "text": "Checking scene"],
        ]
        let text: JSONValue = [
            "sessionUpdate": "agent_message_chunk",
            "content": ["type": "text", "text": "Done!"],
        ]
        let toolStart: JSONValue = [
            "sessionUpdate": "tool_call",
            "toolCallId": "tc-1",
            "title": "mcp__arclight__scene_get: intro",
            "rawInput": ["scene": "intro"],
        ]
        let toolEnd: JSONValue = [
            "sessionUpdate": "tool_call_update",
            "toolCallId": "tc-1",
            "status": "completed",
            "content": [["type": "content", "content": ["type": "text", "text": "ok"]]],
        ]
        let usage: JSONValue = [
            "sessionUpdate": "usage_update",
            "size": 128000,
            "used": 4200,
        ]
        #expect(p.feed(thought) == [.thinking("Checking scene")])
        #expect(p.feed(toolStart) == [.toolStart(id: "tc-1", name: "scene_get", input: #"{"scene":"intro"}"#)])
        #expect(p.feed(toolEnd) == [.toolEnd(id: "tc-1", ok: true, summary: "ok", image: nil)])
        #expect(p.feed(text) == [.text("Done!")])
        #expect(
            p.feed(usage) == [
                .usage(
                    ChatUsage(
                        scope: .request, model: "deepseek-v4.1-flash-1017", tokens: ChatTokens(input: 4200),
                        contextWindow: 128000))
            ])
        #expect(p.contextWindow == 128000)

        // ask_choice (with Hermes gateway's per-session editor prefix) becomes a choice card when completed.
        let choiceStart: JSONValue = [
            "sessionUpdate": "tool_call",
            "toolCallId": "tc-2",
            "title": "mcp__editor_arclight_a1b2c3d4__ask_choice: brief",
            "rawInput": [
                "stage": "look",
                "question": "Which style?",
                "options": [["id": "a", "title": "Bold", "visual": ["scene": "look-a", "time": 0.5]]],
            ],
        ]
        #expect(p.feed(choiceStart).isEmpty)
        let choiceEnd: JSONValue = [
            "sessionUpdate": "tool_call_update",
            "toolCallId": "tc-2",
            "status": "completed",
            "rawOutput": "Shown",
        ]
        guard case .choice(let c)? = p.feed(choiceEnd).first else {
            Issue.record("expected choice event")
            return
        }
        #expect(c.id == "tc-2" && c.stage == .look && c.options.first?.title == "Bold")
    }

    @Test func hermesBackendRunsACPSessionHandlesPermissionsAndUsageDelta() async throws {
        let transport = FakeACPTransport()
        var turn = 0
        transport.onSend = { msg, t in
            guard let method = msg["method"]?.string, let id = msg["id"] else { return }
            switch method {
            case "initialize":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
            case "session/new":
                t.push([
                    "jsonrpc": "2.0", "id": id,
                    "result": [
                        "sessionId": "hermes-sess-1",
                        "models": ["currentModelId": "deepseek-v4.1-flash-1017"],
                    ],
                ])
            case "session/set_config_option":
                t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
            case "session/prompt":
                turn += 1
                // Arclight's own tools are confined to the project: their permission prompts auto-approve.
                if turn == 1 {
                    t.push([
                        "jsonrpc": "2.0", "id": 99, "method": "session/request_permission",
                        "params": [
                            "sessionId": "hermes-sess-1",
                            "toolCall": [
                                "toolCallId": "tc-mcp", "title": "mcp__arclight__scene_apply: main", "kind": "edit",
                                "rawInput": ["scene": "main"],
                            ],
                            "options": [
                                ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                                ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                            ],
                        ],
                    ])
                }
                t.push([
                    "jsonrpc": "2.0", "method": "session/update",
                    "params": [
                        "sessionId": "hermes-sess-1",
                        "update": [
                            "sessionUpdate": "agent_message_chunk",
                            "content": ["type": "text", "text": .string("Reply \(turn)")],
                        ],
                    ],
                ])
                let totalIn = turn == 1 ? 100 : 250
                let totalOut = turn == 1 ? 40 : 90
                t.push([
                    "jsonrpc": "2.0", "id": id,
                    "result": [
                        "stopReason": "end_turn",
                        "usage": ["inputTokens": .number(Double(totalIn)), "outputTokens": .number(Double(totalOut))],
                    ],
                ])
            default:
                break
            }
        }

        let backend = HermesChatBackend(
            transport: transport, effort: .high, projectPath: "/tmp/Demo.arclight",
            serverCommand: "/Apps/arclight", session: nil)
        let collector = EventCollector()
        try await backend.send("Hello", attachments: [], context: "<editor>s1</editor>") { collector.add($0) }

        #expect(backend.cliSession == "hermes-sess-1")
        #expect(backend.activeModel == "deepseek-v4.1-flash-1017")
        #expect(
            collector.events == [
                .text("Reply 1"),
                .usage(
                    ChatUsage(
                        scope: .turn, model: "deepseek-v4.1-flash-1017",
                        tokens: ChatTokens(input: 100, output: 40))),
            ])

        // Verify session/new attached Arclight's MCP server and permission request got approved.
        let newSessionReq = transport.sent.first { $0["method"]?.string == "session/new" }
        let mcp = newSessionReq?["params"]?["mcpServers"]?.array?.first
        #expect(mcp?["name"]?.string == "arclight")
        #expect(mcp?["command"]?.string == "/Apps/arclight")
        #expect(mcp?["args"]?.array == ["mcp", "--project", "/tmp/Demo.arclight", "--chat"])

        let permResp = transport.sent.first { $0["id"] == 99 }
        #expect(permResp?["result"]?["outcome"]?["optionId"]?.string == "allow_once")

        // Second turn should report only the delta (150 in, 50 out) and NOT re-send system instructions.
        collector.clear()
        try await backend.send("Follow up", attachments: [], context: nil) { collector.add($0) }
        #expect(
            collector.events == [
                .text("Reply 2"),
                .usage(
                    ChatUsage(
                        scope: .turn, model: "deepseek-v4.1-flash-1017",
                        tokens: ChatTokens(input: 150, output: 50))),
            ])
        let prompts = transport.sent.filter { $0["method"]?.string == "session/prompt" }
        #expect(prompts.count == 2)
        let firstBlocks = prompts[0]["params"]?["prompt"]?.array ?? []
        let secondBlocks = prompts[1]["params"]?["prompt"]?.array ?? []
        #expect(firstBlocks.first?["text"]?.string?.contains("<arclight_instructions>") == true)
        #expect(secondBlocks.allSatisfy { !($0["text"]?.string?.contains("<arclight_instructions>") ?? false) })
    }

    @Test func hermesPermissionPolicy() {
        let root = "/tmp/Demo.arclight"
        #expect(HermesChatBackend.isArclightTool("mcp__arclight__scene_get: main"))
        #expect(HermesChatBackend.isArclightTool("mcp__editor_arclight_a1b2__ask_choice: brief"))
        #expect(HermesChatBackend.isArclightTool("mcp_arclight_scene_apply"))
        #expect(!HermesChatBackend.isArclightTool("write_file: a.txt"))
        #expect(
            HermesChatBackend.permissionDecision(title: "mcp__arclight__scene_apply", call: nil, projectPath: root)
                == .allow)
        #expect(
            HermesChatBackend.permissionDecision(title: "read_file", call: ["kind": "read"], projectPath: root)
                == .allow)
        #expect(
            HermesChatBackend.permissionDecision(title: "shell", call: ["kind": "execute"], projectPath: root) == .ask)
        let inside: JSONValue = ["kind": "edit", "locations": [["path": "assets/a.png"]]]
        #expect(HermesChatBackend.permissionDecision(title: "write_file", call: inside, projectPath: root) == .ask)
        let outside: JSONValue = ["kind": "edit", "rawInput": ["path": "/etc/hosts"]]
        guard case .deny(let why) = HermesChatBackend.permissionDecision(title: "write_file", call: outside, projectPath: root)
        else {
            Issue.record("outside write not denied")
            return
        }
        #expect(why.contains("/etc/hosts"))
        let escape: JSONValue = ["kind": "edit", "rawInput": ["path": "../evil.txt"]]
        guard case .deny = HermesChatBackend.permissionDecision(title: "write_file", call: escape, projectPath: root) else {
            Issue.record("traversal not denied")
            return
        }
        #expect(HermesChatBackend.insideProject("assets/a.png", root: root))
        #expect(!HermesChatBackend.insideProject("/etc/hosts", root: root))
    }

    @Test func hermesApprovalCardWaitsForTheUser() async throws {
        let transport = FakeACPTransport()
        var promptId: JSONValue?
        transport.onSend = { msg, t in
            if let method = msg["method"]?.string, let id = msg["id"] {
                switch method {
                case "initialize":
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
                case "session/new":
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["sessionId": "s-approval"]])
                case "session/set_config_option":
                    t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
                case "session/prompt":
                    promptId = id
                    t.push([
                        "jsonrpc": "2.0", "id": 99, "method": "session/request_permission",
                        "params": [
                            "sessionId": "s-approval",
                            "toolCall": [
                                "toolCallId": "tc-write", "title": "write_file: notes.txt", "kind": "edit",
                                "rawInput": ["path": "notes.txt", "content": "hello"],
                            ],
                            "options": [
                                ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                                ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                            ],
                        ],
                    ])
                default: break
                }
            } else if msg["id"]?.double == 99, msg["result"] != nil, let pid = promptId {
                t.push([
                    "jsonrpc": "2.0", "method": "session/update",
                    "params": [
                        "sessionId": "s-approval",
                        "update": [
                            "sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": "Wrote it."],
                        ],
                    ],
                ])
                t.push(["jsonrpc": "2.0", "id": pid, "result": ["stopReason": "end_turn"]])
            }
        }
        let backend = HermesChatBackend(
            transport: transport, projectPath: "/tmp/Demo.arclight", serverCommand: "/Apps/arclight", session: nil)
        let collector = EventCollector()
        let sendTask = Task { try await backend.send("Write notes", attachments: [], context: nil) { collector.add($0) } }
        var approval: ChatApproval?
        for _ in 0..<300 where approval == nil {
            approval = collector.events.compactMap { if case .approval(let a) = $0 { return a } else { return nil } }.first
            if approval == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        }
        guard let a = approval else {
            Issue.record("no approval card")
            sendTask.cancel()
            return
        }
        #expect(a.tool == "write_file" && a.detail.contains("notes.txt"))
        #expect(transport.sentMessages.first { $0["id"]?.double == 99 } == nil)
        backend.resolveApproval(a.id, option: "allow_once")
        try await sendTask.value
        let resp = transport.sentMessages.first { $0["id"]?.double == 99 }
        #expect(resp?["result"]?["outcome"]?["optionId"]?.string == "allow_once")
        #expect(collector.events.contains(.text("Wrote it.")))
    }

    @Test func hermesDeniesWritesOutsideTheProjectAndAllowsReads() async throws {
        let transport = FakeACPTransport()
        var turn = 0
        transport.onSend = { msg, t in
            guard let method = msg["method"]?.string, let id = msg["id"] else { return }
            switch method {
            case "initialize":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
            case "session/new":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["sessionId": "s-guard"]])
            case "session/set_config_option":
                t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
            case "session/prompt":
                turn += 1
                let call: JSONValue =
                    turn == 1
                    ? [
                        "toolCallId": "tc-bad", "title": "write_file: hosts", "kind": "edit",
                        "rawInput": ["path": "/etc/hosts"],
                    ]
                    : [
                        "toolCallId": "tc-read", "title": "read_file: hosts", "kind": "read",
                        "rawInput": ["path": "/etc/hosts"],
                    ]
                t.push([
                    "jsonrpc": "2.0", "id": .number(Double(100 + turn)), "method": "session/request_permission",
                    "params": [
                        "sessionId": "s-guard", "toolCall": call,
                        "options": [
                            ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                            ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                        ],
                    ],
                ])
                t.push(["jsonrpc": "2.0", "id": id, "result": ["stopReason": "end_turn"]])
            default: break
            }
        }
        let backend = HermesChatBackend(
            transport: transport, projectPath: "/tmp/Demo.arclight", serverCommand: "/Apps/arclight", session: nil)
        let collector = EventCollector()
        try await backend.send("one", attachments: [], context: nil) { collector.add($0) }
        let denied = transport.sentMessages.first { $0["id"]?.double == 101 }
        #expect(denied?["result"]?["outcome"]?["optionId"]?.string == "deny")
        #expect(
            collector.events.contains { if case .notice(let s) = $0 { return s.contains("/etc/hosts") } else { return false } })
        collector.clear()
        try await backend.send("two", attachments: [], context: nil) { collector.add($0) }
        let allowed = transport.sentMessages.first { $0["id"]?.double == 102 }
        #expect(allowed?["result"]?["outcome"]?["optionId"]?.string == "allow_once")
    }

    @Test func hermesSettingsAndPresenceDisplayName() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hermes-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        ChatSettings.withOverrideURL(dir.appendingPathComponent("s.json")) {
            ChatSettings.backend = .hermes
            #expect(ChatSettings.backend == .hermes)
            ChatSettings.hermesPath = "/custom/hermes"
            #expect(ChatSettings.hermesPath == "/custom/hermes")
            ChatSettings.hermesPath = ""
            #expect(ChatSettings.hermesPath == "")
            ChatSettings.hermesModel = "alibaba-token-plan:qwen4-max"
            #expect(ChatSettings.hermesModel == "alibaba-token-plan:qwen4-max")
            ChatSettings.hermesModel = ""
            #expect(ChatSettings.hermesModel == "")
            // Claude CLI is official without experimental flags.
            ChatSettings.backend = .cli
            #expect(ChatSettings.backend == .cli)
        }

        let snap = HermesModelCatalog.parse([
            "currentModelId": "alibaba-token-plan:deepseek-v4.1-flash-1017",
            "availableModels": [
                [
                    "modelId": "alibaba-token-plan:qwen4-max",
                    "name": "Alibaba Cloud (Token Plan) · qwen4-max",
                    "description": "Provider: Alibaba Cloud (Token Plan)",
                ],
                [
                    "modelId": "alibaba-token-plan:deepseek-v4.1-flash-1017",
                    "name": "Alibaba Cloud (Token Plan) · deepseek-v4.1-flash-1017",
                    "description": "Provider: Alibaba Cloud (Token Plan) • current",
                ],
            ],
        ])
        #expect(snap.current == "alibaba-token-plan:deepseek-v4.1-flash-1017")
        #expect(snap.models.count == 2)
        #expect(snap.models[0].shortName == "qwen4-max")
        #expect(snap.models[0].provider == "Alibaba Cloud (Token Plan)")
        #expect(snap.models[1].provider == "Alibaba Cloud (Token Plan)")
        #expect(HermesModelOption.shortId("alibaba-token-plan:qwen4-max") == "qwen4-max")

        #expect(AgentPresence.displayName("hermes-agent") == "Hermes")
        #expect(AgentPresence.displayName("hermes") == "Hermes")
    }

    @Test func alibabaImageProviderCatalogSizingAndEnvKey() throws {
        #expect(ModelCatalog.isAlibabaModel("alibaba/qwen-image-3.0-pro"))
        #expect(ModelCatalog.isAlibabaModel("qwen-image-3.0-pro"))
        #expect(ModelCatalog.isAlibabaModel("wan2.7-image"))
        #expect(ModelCatalog.isAlibabaModel("wan2.7-image-pro"))
        #expect(!ModelCatalog.isAlibabaModel("fal-ai/flux-2-pro"))

        #expect(AlibabaImageProvider.apiModelName("alibaba/qwen-image-3.0-pro") == "qwen-image-3.0-pro")
        #expect(
            AlibabaImageProvider.resolveEndpoint(
                baseURL: "https://token-plan.ap-southeast-1.maas.aliyuncs.com/compatible-mode/v1"
            ).absoluteString
                == "https://token-plan.ap-southeast-1.maas.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation"
        )
        #expect(AlibabaImageProvider.sizeParameter(model: "wan2.7-image", width: 1024, height: 1024) == "1K")
        #expect(AlibabaImageProvider.sizeParameter(model: "wan2.7-image-pro", width: 1920, height: 1080) == "2K")
        #expect(AlibabaImageProvider.sizeParameter(model: "qwen-image-3.0-pro", width: 1024, height: 1024) == "1024*1024")

        let response: JSONValue = [
            "output": [
                "choices": [
                    ["message": ["content": [["type": "image", "image": "https://example.com/gen.png"]]]]
                ]
            ]
        ]
        #expect(AlibabaImageProvider.imageURL(in: response) == "https://example.com/gen.png")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("alibaba-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let envFile = dir.appendingPathComponent(".env")
        try "ALIBABA_TOKEN_PLAN_API_KEY=\"sk-sp-test-123\"\n".write(to: envFile, atomically: true, encoding: .utf8)
        let saved = KeychainStore.backend
        defer { KeychainStore.backend = saved }
        let counting = CountingKeychain()
        KeychainStore.backend = counting
        #expect(KeychainStore.alibabaKey(environment: [:], hermesEnvPath: envFile) == "sk-sp-test-123")
        // .env lookup wins before Keychain, so zero Keychain queries happen.
        #expect(counting.reads.isEmpty)
        if KeychainStore.alibabaKey() != nil {
            _ = KeychainStore.hasAnyImageKey
            #expect(!counting.reads.contains("fal"))
        }
    }

    @Test func turnTokensPerSecondAndHermesPlanAndModelTimeTracking() throws {
        let t0 = Date(timeIntervalSince1970: 1000)
        var turn = ChatTurn(item: "u1", backend: .hermes, model: "qwen4-max", started: t0)
        #expect(turn.tokensPerSecond == nil)
        turn.tokens = ChatTokens(input: 100, output: 200)
        turn.finished = t0.addingTimeInterval(10)
        // Without modelTime, falls back to duration: 200 / 10 = 20 tok/s.
        #expect(abs((turn.tokensPerSecond ?? 0) - 20.0) < 1e-6)
        // With modelTime excluding tool stalls, uses modelTime: 200 / 4 = 50 tok/s.
        turn.modelTime = 4.0
        #expect(abs((turn.tokensPerSecond ?? 0) - 50.0) < 1e-6)
        // Zero output tokens reports nil speed.
        turn.tokens.output = 0
        #expect(turn.tokensPerSecond == nil)

        var p = HermesUpdateParser(model: "qwen4-max")
        p.beginTurn(now: t0)
        _ = p.feed(["sessionUpdate": "agent_thought_chunk", "content": ["type": "text", "text": "thinking"]], now: t0.addingTimeInterval(2))
        // Start tool at t+2, end tool at t+7 (5s spent in tool should not count toward model generation time).
        _ = p.feed(
            [
                "sessionUpdate": "tool_call", "toolCallId": "tc-tool", "title": "render_frames",
                "rawInput": ["scene": "s"],
            ],
            now: t0.addingTimeInterval(2))
        _ = p.feed(
            [
                "sessionUpdate": "tool_call_update", "toolCallId": "tc-tool", "status": "completed",
                "rawOutput": "ok",
            ],
            now: t0.addingTimeInterval(7))
        _ = p.feed(
            ["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": "done"]],
            now: t0.addingTimeInterval(10))
        let mt = p.finalizeModelTime(now: t0.addingTimeInterval(10))
        #expect(abs(mt - 5.0) < 1e-6)

        // ACP plan notification translates into ChatPlan steps with unique titles.
        let planEv = p.feed([
            "sessionUpdate": "plan",
            "entries": [
                ["content": "Build scene", "status": "completed"],
                ["content": "Check frames", "status": "in_progress"],
                ["content": "Check frames", "status": "pending"],
                ["content": "[cancelled] Skip extra", "status": "completed"],
            ],
        ])
        guard case .plan(let plan)? = planEv.first else {
            Issue.record("expected plan event")
            return
        }
        #expect(plan.steps.count == 4)
        #expect(plan.steps[0].status == .done)
        #expect(plan.steps[1].status == .active)
        #expect(plan.steps[2].title == "Check frames (3)" && plan.steps[2].status == .pending)
        #expect(plan.steps[3].status == .skipped && plan.steps[3].title == "Skip extra")
    }
}

private final class CountingKeychain: KeychainStore.Backend {
    var reads: [String] = []
    private var store: [String: String] = [:]
    func read(_ account: String) -> String? {
        reads.append(account)
        return store[account]
    }
    func write(_ account: String, _ value: String?) throws {
        if let value { store[account] = value } else { store.removeValue(forKey: account) }
    }
}

private final class EventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [ChatEvent] = []
    func add(_ e: ChatEvent) { lock.withLock { items.append(e) } }
    func clear() { lock.withLock { items.removeAll() } }
    var events: [ChatEvent] { lock.withLock { items } }
}
