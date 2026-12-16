import Foundation
import Testing

@testable import ArclightCore

@Suite struct EditorToolIsolationTests {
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

    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ChatEvent] = []
        func add(_ e: ChatEvent) { lock.withLock { list.append(e) } }
        var events: [ChatEvent] { lock.withLock { list } }
    }

    static func hasPair(_ args: [String], _ first: String, _ second: String) -> Bool {
        args.indices.dropLast().contains { args[$0] == first && args[$0 + 1] == second }
    }

    @Test func codexArgumentsIsolateEditorToolsAndPreserveImageAndApproval() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("isolation-codex-args-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let backend = CodexChatBackend(
            executable: URL(fileURLWithPath: "/usr/local/bin/codex"),
            model: "gpt-5.4", effort: .high, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil)
        let args = backend.arguments(resume: nil, approveMCP: true)
        #expect(args.prefix(3) == ["exec", "--json", "--skip-git-repo-check"])
        #expect(args.contains("sandbox_mode=\"read-only\""))
        #expect(args.contains("mcp_servers.arclight.enabled=true"))
        #expect(args.contains("mcp_servers.arclight.default_tools_approval_mode=\"approve\""))
        #expect(args.contains { $0.contains("\"--native-image-gen\"") })
        for feature in [
            "shell_tool", "plugins", "apps", "hooks", "browser_use", "computer_use", "memories", "tool_suggest",
            "multi_agent", "multi_agent_v2",
        ] {
            #expect(Self.hasPair(args, "--disable", feature))
        }
        #expect(Self.hasPair(args, "--enable", "image_generation"))
        for override in [
            "agents.enabled=false", "web_search=\"disabled\"", "skills.include_instructions=false",
            "project_doc_max_bytes=0",
        ] {
            #expect(Self.hasPair(args, "-c", override))
        }
        let resumed = backend.arguments(resume: "thread-1", approveMCP: false)
        #expect(!resumed.contains { $0.contains("default_tools_approval_mode") })
        #expect(Self.hasPair(resumed, "--disable", "shell_tool"))
        #expect(Self.hasPair(resumed, "-c", "skills.include_instructions=false"))
        #expect(resumed.suffix(3) == ["resume", "thread-1", "-"])
    }

    @Test func codexRetriesFreshSessionWithEditorContextAfterFailure() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("isolation-codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let logFile = dir.appendingPathComponent("invocations.log")
        let countFile = dir.appendingPathComponent("count")
        let mock = dir.appendingPathComponent("mock-codex")
        let script = """
            #!/bin/sh
            LOG="\(logFile.path)"
            COUNT_FILE="\(countFile.path)"
            STDIN_DATA="$(cat)"
            printf 'ARGS:%s\nSTDIN:%s\n---\n' "$*" "$STDIN_DATA" >> "$LOG"
            N=0
            if [ -f "$COUNT_FILE" ]; then N=$(cat "$COUNT_FILE"); fi
            N=$((N + 1))
            echo "$N" > "$COUNT_FILE"
            if [ "$N" -eq 1 ]; then
              echo '{"type":"thread.started","thread_id":"th-failed"}'
              echo 'transient failure' >&2
              exit 1
            fi
            echo '{"type":"thread.started","thread_id":"th-recovered"}'
            echo '{"type":"turn.started"}'
            echo '{"type":"item.completed","item":{"id":"a1","type":"agent_message","text":"Recovered"}}'
            echo '{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":5}}'
            """
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)
        let backend = CodexChatBackend(
            executable: mock, model: "gpt-5.4", effort: .medium, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil)

        let c1 = Collector()
        do {
            try await backend.send("first", attachments: [], context: "<editor>first</editor>") { c1.add($0) }
            Issue.record("expected first fresh session to fail")
        } catch {}
        #expect(backend.cliSession == nil)

        let c2 = Collector()
        try await backend.send("second", attachments: [], context: "<editor>retry</editor>") { c2.add($0) }
        #expect(backend.cliSession == "th-recovered")
        #expect(c2.events.contains(.text("Recovered")))

        let log = try String(contentsOf: logFile, encoding: .utf8)
        let runs = log.components(separatedBy: "---\n").filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        #expect(runs.count == 2)
        #expect(runs[0].contains("<editor>first</editor>"))
        let secondArgs =
            runs[1].split(separator: "\n").map(String.init).first { $0.hasPrefix("ARGS:") } ?? ""
        #expect(!secondArgs.contains("resume"))
        #expect(runs[1].contains("<arclight_instructions>"))
        #expect(runs[1].contains(EditorToolIsolation.codexInstructions))
        #expect(runs[1].contains("<editor>retry</editor>"))
        #expect(runs[1].contains("second"))
    }

    @Test func hermesEnvironmentDropsPolicyAndAutomationOverrides() {
        let input = [
            "PATH": "/usr/bin",
            "HERMES_HOME": "/tmp/hermes-home",
            "HERMES_YOLO_MODE": "1",
            "HERMES_YOLO": "1",
            "HERMES_SAFE_MODE": "1",
            "HERMES_IGNORE_USER_CONFIG": "1",
            "HERMES_IGNORE_RULES": "1",
            "HERMES_ACCEPT_HOOKS": "1",
            "HERMES_ENABLE_PROJECT_PLUGINS": "1",
            "HERMES_ACP_AUTO_APPROVE": "1",
        ]
        let clean = EditorToolIsolation.hermesEnvironment(input)
        #expect(clean["PATH"] == "/usr/bin")
        #expect(clean["HERMES_HOME"] == "/tmp/hermes-home")
        for key in [
            "HERMES_YOLO_MODE", "HERMES_YOLO", "HERMES_SAFE_MODE", "HERMES_IGNORE_USER_CONFIG", "HERMES_IGNORE_RULES",
            "HERMES_ACCEPT_HOOKS", "HERMES_ENABLE_PROJECT_PLUGINS", "HERMES_ACP_AUTO_APPROVE",
        ] {
            #expect(clean[key] == nil)
        }
    }

    @Test func hermesPermissionPolicyDeniesUnrelatedHostTools() {
        let root = "/tmp/Demo.arclight"
        for title in [
            "session_search", "session_search: earlier chats", "chat_history_lookup", "skills_list",
            "skill_view: demo", "skill_manage", "delegate_task", "execute_code", "browser_exec", "cronjob_manage",
            "manage_connections", "memory", "kanban_create",
        ] {
            if case .deny(let why) = HermesChatBackend.permissionDecision(
                title: title, call: ["kind": "search"], projectPath: root)
            {
                #expect(why.contains("Blocked"))
            } else {
                Issue.record("expected deny for \(title)")
            }
        }
        if case .ask = HermesChatBackend.permissionDecision(
            title: "unknown_plugin_tool", call: ["kind": "read"], projectPath: root)
        {
        } else {
            Issue.record("unknown read tool should ask")
        }
        #expect(
            HermesChatBackend.permissionDecision(
                title: "read_file: project.json", call: ["kind": "read", "rawInput": ["path": "project.json"]],
                projectPath: root) == .allow)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "search_files", call: ["kind": "search"], projectPath: root) == .allow)
        #expect(
            HermesChatBackend.permissionDecision(title: "shell", call: ["kind": "execute"], projectPath: root) == .ask)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "web_fetch", call: ["kind": "fetch"], projectPath: root) == .ask)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "mcp__arclight__scene_get", call: nil, projectPath: root) == .allow)
    }

    @Test func hermesRetriesFailedFreshSessionWithEditorContext() async throws {
        let transport = FakeACPTransport()
        var newAttempts = 0
        transport.onSend = { msg, t in
            guard let method = msg["method"]?.string, let id = msg["id"] else { return }
            switch method {
            case "initialize":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
            case "session/new":
                newAttempts += 1
                if newAttempts == 1 {
                    t.push(["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": "new session failed"]])
                } else {
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["sessionId": "s-retry"]])
                }
            case "session/set_config_option":
                t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
            case "session/prompt":
                t.push([
                    "jsonrpc": "2.0", "method": "session/update",
                    "params": [
                        "sessionId": "s-retry",
                        "update": [
                            "sessionUpdate": "agent_message_chunk",
                            "content": ["type": "text", "text": "Recovered"],
                        ],
                    ],
                ])
                t.push(["jsonrpc": "2.0", "id": id, "result": ["stopReason": "end_turn"]])
            default:
                break
            }
        }
        let backend = HermesChatBackend(
            transport: transport, effort: .medium, projectPath: "/tmp/Demo.arclight",
            serverCommand: "/Apps/arclight", session: nil)
        backend.fallbackHandoff = "<handoff>Keep me</handoff>"

        do {
            try await backend.send("first", attachments: [], context: "<editor>first</editor>") { _ in }
            Issue.record("expected first fresh session to fail")
        } catch {}
        #expect(backend.cliSession == nil)

        let collector = Collector()
        try await backend.send("second", attachments: [], context: "<editor>retry</editor>") { collector.add($0) }
        #expect(backend.cliSession == "s-retry")
        #expect(collector.events.contains(.text("Recovered")))

        let prompts = transport.sentMessages.filter { $0["method"]?.string == "session/prompt" }
        #expect(prompts.count == 1)
        let texts = (prompts[0]["params"]?["prompt"]?.array ?? []).compactMap { $0["text"]?.string }
        let joined = texts.joined(separator: "\n")
        #expect(joined.contains("<arclight_instructions>"))
        #expect(joined.contains(EditorToolIsolation.hermesInstructions))
        #expect(joined.contains(EditorToolIsolation.hermesReminder))
        #expect(joined.contains("<handoff>Keep me</handoff>"))
        #expect(joined.contains("<editor>retry</editor>"))
        #expect(joined.contains("second"))
    }

    @Test func hermesRetryAfterFailedFirstTurnResendsEditorContext() async throws {
        let transport = FakeACPTransport()
        var promptAttempts = 0
        transport.onSend = { msg, t in
            guard let method = msg["method"]?.string, let id = msg["id"] else { return }
            switch method {
            case "initialize":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
            case "session/new":
                t.push(["jsonrpc": "2.0", "id": id, "result": ["sessionId": "s-prompt"]])
            case "session/set_config_option":
                t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
            case "session/prompt":
                promptAttempts += 1
                if promptAttempts == 1 {
                    t.push(["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": "turn failed"]])
                } else {
                    t.push([
                        "jsonrpc": "2.0", "method": "session/update",
                        "params": [
                            "sessionId": "s-prompt",
                            "update": [
                                "sessionUpdate": "agent_message_chunk",
                                "content": ["type": "text", "text": "Second reply"],
                            ],
                        ],
                    ])
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["stopReason": "end_turn"]])
                }
            default:
                break
            }
        }
        let backend = HermesChatBackend(
            transport: transport, effort: .medium, projectPath: "/tmp/Demo.arclight",
            serverCommand: "/Apps/arclight", session: nil)
        backend.fallbackHandoff = "<handoff>Keep turn</handoff>"

        do {
            try await backend.send("first", attachments: [], context: "<editor>first</editor>") { _ in }
            Issue.record("expected first turn to fail")
        } catch {}
        #expect(backend.cliSession == "s-prompt")

        let collector = Collector()
        try await backend.send("second", attachments: [], context: "<editor>retry</editor>") { collector.add($0) }
        #expect(collector.events.contains(.text("Second reply")))
        let prompts = transport.sentMessages.filter { $0["method"]?.string == "session/prompt" }
        #expect(prompts.count == 2)
        let texts = (prompts[1]["params"]?["prompt"]?.array ?? []).compactMap { $0["text"]?.string }
        let joined = texts.joined(separator: "\n")
        #expect(joined.contains("<arclight_instructions>"))
        #expect(joined.contains(EditorToolIsolation.hermesInstructions))
        #expect(joined.contains(EditorToolIsolation.hermesReminder))
        #expect(joined.contains("<handoff>Keep turn</handoff>"))
        #expect(joined.contains("<editor>retry</editor>"))
        #expect(joined.contains("second"))
    }
}
