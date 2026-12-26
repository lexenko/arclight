import Foundation
import Testing

@testable import ArclightCore

extension HermesChatTests {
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
            HermesChatBackend.permissionDecision(
                title: "read_file", call: ["kind": "read", "rawInput": ["path": "project.json"]], projectPath: root)
                == .allow)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "read_file", call: ["kind": "read", "rawInput": ["path": "/etc/hosts"]], projectPath: root)
                == .ask)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "read_file", call: ["kind": "read", "rawInput": ["path": "~/.ssh/id_ed2551"]], projectPath: root)
                == .ask)
        #expect(
            HermesChatBackend.permissionDecision(
                title: "web_fetch", call: ["kind": "fetch", "rawInput": ["url": "https://example.com"]],
                projectPath: root)
                == .ask)
        #expect(!HermesChatBackend.insideProject("~/.hermes/.env", root: root))
        #expect(
            HermesChatBackend.permissionDecision(title: "shell", call: ["kind": "execute"], projectPath: root) == .ask)
        let inside: JSONValue = ["kind": "edit", "locations": [["path": "assets/a.png"]]]
        #expect(HermesChatBackend.permissionDecision(title: "write_file", call: inside, projectPath: root) == .ask)
        let outside: JSONValue = ["kind": "edit", "rawInput": ["path": "/etc/hosts"]]
        guard
            case .deny(let why) = HermesChatBackend.permissionDecision(
                title: "write_file", call: outside, projectPath: root)
        else {
            Issue.record("outside write not denied")
            return
        }
        #expect(why.contains("/etc/hosts"))
        let escape: JSONValue = ["kind": "edit", "rawInput": ["path": "../evil.txt"]]
        guard case .deny = HermesChatBackend.permissionDecision(title: "write_file", call: escape, projectPath: root)
        else {
            Issue.record("traversal not denied")
            return
        }
        #expect(HermesChatBackend.insideProject("assets/a.png", root: root))
        #expect(!HermesChatBackend.insideProject("/etc/hosts", root: root))
    }

    @Test func hermesApprovalCardWaitsForTheUser() async throws {
        let transport = TestRPCTransport()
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
        let collector = ChatEventRecorder()
        let sendTask = Task {
            try await backend.send("Write notes", attachments: [], context: nil) { collector.add($0) }
        }
        var approval: ChatApproval?
        for _ in 0..<300 where approval == nil {
            approval =
                collector.events.compactMap { if case .approval(let a) = $0 { return a } else { return nil } }.first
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

    @Test func hermesDeniesWritesOutsideTheProjectAndAsksOnOutsideReads() async throws {
        let transport = TestRPCTransport()
        var promptIds: [Int: JSONValue] = [:]
        var turn = 0
        transport.onSend = { msg, t in
            if let method = msg["method"]?.string, let id = msg["id"] {
                switch method {
                case "initialize":
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": 1]])
                case "session/new":
                    t.push(["jsonrpc": "2.0", "id": id, "result": ["sessionId": "s-guard"]])
                case "session/set_config_option":
                    t.push(["jsonrpc": "2.0", "id": id, "result": [:]])
                case "session/prompt":
                    turn += 1
                    promptIds[turn] = id
                    switch turn {
                    case 1:
                        t.push([
                            "jsonrpc": "2.0", "id": 101, "method": "session/request_permission",
                            "params": [
                                "sessionId": "s-guard",
                                "toolCall": [
                                    "toolCallId": "tc-bad", "title": "write_file: hosts", "kind": "edit",
                                    "rawInput": ["path": "/etc/hosts"],
                                ],
                                "options": [
                                    ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                                    ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                                ],
                            ],
                        ])
                        t.push(["jsonrpc": "2.0", "id": id, "result": ["stopReason": "end_turn"]])
                    case 2:
                        t.push([
                            "jsonrpc": "2.0", "id": 102, "method": "session/request_permission",
                            "params": [
                                "sessionId": "s-guard",
                                "toolCall": [
                                    "toolCallId": "tc-in", "title": "read_file: project.json", "kind": "read",
                                    "rawInput": ["path": "/tmp/Demo.arclight/project.json"],
                                ],
                                "options": [
                                    ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                                    ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                                ],
                            ],
                        ])
                        t.push(["jsonrpc": "2.0", "id": id, "result": ["stopReason": "end_turn"]])
                    default:
                        t.push([
                            "jsonrpc": "2.0", "id": 103, "method": "session/request_permission",
                            "params": [
                                "sessionId": "s-guard",
                                "toolCall": [
                                    "toolCallId": "tc-out", "title": "read_file: hosts", "kind": "read",
                                    "rawInput": ["path": "/etc/hosts"],
                                ],
                                "options": [
                                    ["optionId": "allow_once", "kind": "allow_once", "name": "Allow once"],
                                    ["optionId": "deny", "kind": "reject_once", "name": "Deny"],
                                ],
                            ],
                        ])
                    }
                default: break
                }
            } else if msg["id"]?.double == 103, msg["result"] != nil, let pid = promptIds[3] {
                t.push(["jsonrpc": "2.0", "id": pid, "result": ["stopReason": "end_turn"]])
            }
        }
        let backend = HermesChatBackend(
            transport: transport, projectPath: "/tmp/Demo.arclight", serverCommand: "/Apps/arclight", session: nil)
        let collector = ChatEventRecorder()
        try await backend.send("one", attachments: [], context: nil) { collector.add($0) }
        let denied = transport.sentMessages.first { $0["id"]?.double == 101 }
        #expect(denied?["result"]?["outcome"]?["optionId"]?.string == "deny")
        #expect(
            collector.events.contains {
                if case .notice(let s) = $0 { return s.contains("/etc/hosts") } else { return false }
            })
        collector.clear()
        try await backend.send("two", attachments: [], context: nil) { collector.add($0) }
        let allowed = transport.sentMessages.first { $0["id"]?.double == 102 }
        #expect(allowed?["result"]?["outcome"]?["optionId"]?.string == "allow_once")

        collector.clear()
        let task = Task {
            try await backend.send("three", attachments: [], context: nil) { collector.add($0) }
        }
        var approval: ChatApproval?
        for _ in 0..<300 where approval == nil {
            approval =
                collector.events.compactMap { if case .approval(let a) = $0 { return a } else { return nil } }.first
            if approval == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        }
        let ask = try #require(approval)
        #expect(ask.id == "tc-out")
        backend.resolveApproval(ask.id, option: "deny")
        try await task.value
        let outsideRead = transport.sentMessages.first { $0["id"]?.double == 103 }
        #expect(outsideRead?["result"]?["outcome"]?["optionId"]?.string == "deny")
    }

    @Test func pathGuardBlocksSymlinkParentEscape() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pathguard-\(UUID().uuidString)")
        let proj = dir.appendingPathComponent("proj")
        let outside = dir.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = proj.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        #expect(!PathGuard.isInside(link.appendingPathComponent("new.png"), root: proj))
        #expect(PathGuard.isInside(proj.appendingPathComponent("sub/new.png"), root: proj))
    }
}
