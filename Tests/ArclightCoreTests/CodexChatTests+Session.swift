import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

extension CodexChatTests {
    @Test func mockCodexExecutableRunsTurnsResumesAndRetriesWithoutApprovalConfig() async throws {
        CodexChatBackend.noApprovalModeConfig = false
        defer { CodexChatBackend.noApprovalModeConfig = false }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-e2e-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let logFile = dir.appendingPathComponent("invocations.log")
        let mock = dir.appendingPathComponent("mock-codex")
        let script = """
            #!/bin/sh
            LOG="\(logFile.path)"
            STDIN_DATA="$(cat)"
            printf 'ARGS:%s\nSTDIN:%s\n---\n' "$*" "$STDIN_DATA" >> "$LOG"
            if printf '%s' "$*" | grep -q 'default_tools_approval_mode'; then
              echo "unknown config key default_tools_approval_mode" >&2
              exit 2
            fi
            echo '{"type":"thread.started","thread_id":"th-mock-1"}'
            echo '{"type":"turn.started"}'
            echo '{"type":"item.completed","item":{"id":"a1","type":"agent_message","text":"Mock reply"}}'
            echo '{"type":"turn.completed","usage":{"input_tokens":50,"cached_input_tokens":10,"output_tokens":12}}'
            """
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, model: "gpt-5.4", effort: .medium, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil,
            catalog: .init())

        let c1 = ChatEventRecorder()
        try await backend.send("First prompt", attachments: [], context: "<editor>s1</editor>") { event in
            if case .text = event { #expect(backend.runningAuthorSession == "th-mock-1") }
            c1.add(event)
        }
        #expect(backend.runningAuthorSession == nil)
        #expect(backend.cliSession == "th-mock-1")
        #expect(CodexChatBackend.noApprovalModeConfig)
        #expect(c1.events.contains(.text("Mock reply")))
        #expect(
            c1.events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-5.4",
                        tokens: ChatTokens(input: 40, output: 12, cacheRead: 10),
                        contextWindow: 1_050_000))))

        let c2 = ChatEventRecorder()
        try await backend.send("Second prompt", attachments: [], context: nil) { c2.add($0) }
        #expect(c2.events.contains(.text("Mock reply")))

        let log = try String(contentsOf: logFile, encoding: .utf8)
        let runs = log.components(separatedBy: "---\n").filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        #expect(runs.count == 3)
        #expect(runs[1].contains("<arclight_instructions>"))
        #expect(runs[1].contains("First prompt"))
        #expect(runs[2].contains("resume th-mock-1 -"))
        #expect(!runs[2].contains("<arclight_instructions>"))
        #expect(runs[2].contains("Second prompt"))
    }

    @Test func mockCodexTwoTurnIDsAreUnique() async throws {
        CodexChatBackend.noApprovalModeConfig = false
        defer { CodexChatBackend.noApprovalModeConfig = false }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-2turn-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let mock = dir.appendingPathComponent("mock-codex")
        let script = """
            #!/bin/sh
            cat >/dev/null
            echo '{"type":"thread.started","thread_id":"th-2turn"}'
            echo '{"type":"turn.started"}'
            echo '{"type":"item.started","item":{"id":"item_1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"in_progress"}}'
            echo '{"type":"item.completed","item":{"id":"item_1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"completed","result":{"content":[{"type":"text","text":"ok"}]}}}'
            echo '{"type":"item.started","item":{"id":"item_2","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Pick?","options":[{"id":"a","title":"A"}]},"status":"in_progress"}}'
            echo '{"type":"item.completed","item":{"id":"item_2","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Pick?","options":[{"id":"a","title":"A"}]},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}'
            echo '{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":5}}'
            """
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, model: "gpt-5.4", effort: .medium, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil)

        let c1 = ChatEventRecorder()
        try await backend.send("Turn 1", attachments: [], context: nil) { c1.add($0) }
        let c2 = ChatEventRecorder()
        try await backend.send("Turn 2", attachments: [], context: nil) { c2.add($0) }

        func extract(_ events: [ChatEvent]) -> (startID: String?, endID: String?, choiceID: String?) {
            let s = events.compactMap {
                if case .toolStart(let id, _, _) = $0 { return id }; return nil
            }.first
            let e = events.compactMap {
                if case .toolEnd(let id, _, _, _) = $0 { return id }; return nil
            }.first
            let c = events.compactMap {
                if case .choice(let ch) = $0 { return ch.id }; return nil
            }.first
            return (s, e, c)
        }

        let r1 = extract(c1.events)
        let r2 = extract(c2.events)
        #expect(r1.startID != nil && r1.startID == r1.endID)
        #expect(r2.startID != nil && r2.startID == r2.endID)
        #expect(r1.startID != r2.startID)
        #expect(r1.choiceID != nil && r2.choiceID != nil && r1.choiceID != r2.choiceID)
    }

    @Test func legacyTranscriptDecodeDeduplicatesIDsAndPreservesTurnMapping() throws {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var t = ChatTranscript()
        t.items = [
            ChatItem(id: "u1", kind: .user, text: "Hi", created: t0),
            ChatItem(
                id: "item_3", kind: .tool, text: "first", tool: "scene_get", ok: true, created: t0.addingTimeInterval(1)
            ),
            ChatItem(
                id: "item_8", kind: .choice, text: "Which look?",
                choice: ChatChoice(
                    id: "item_8", stage: .look, question: "Which look?",
                    answer: ChatChoice.Answer(picked: ["a"])),
                created: t0.addingTimeInterval(2)),
            ChatItem(
                id: "item_3", kind: .tool, text: "second", tool: "scene_get", ok: true,
                created: t0.addingTimeInterval(11)),
            ChatItem(
                id: "item_15", kind: .choice, text: "Storyboard 1?",
                choice: ChatChoice(id: "item_15", stage: .storyboard, question: "Storyboard 1?"),
                created: t0.addingTimeInterval(12)),
            ChatItem(
                id: "item_8", kind: .choice, text: "Which motion?",
                choice: ChatChoice(id: "item_8", stage: .motion, question: "Which motion?"),
                created: t0.addingTimeInterval(20)),
            ChatItem(
                id: "item_15", kind: .choice, text: "Storyboard 2?",
                choice: ChatChoice(id: "item_15", stage: .storyboard, question: "Storyboard 2?"),
                created: t0.addingTimeInterval(21)),
        ]
        t.turns = [
            ChatTurn(item: "u1", backend: .codex, model: "gpt-5.4", started: t0),
            ChatTurn(item: "item_8", backend: .codex, model: "gpt-5.4", started: t0.addingTimeInterval(10)),
        ]

        let data = try JSONEncoder().encode(t)
        let decoded = try JSONDecoder().decode(ChatTranscript.self, from: data)

        #expect(Set(decoded.items.map(\.id)).count == decoded.items.count)
        for item in decoded.items where item.kind == .choice {
            #expect(item.choice?.id == item.id)
        }
        #expect(decoded.turns[1].item == decoded.items[2].id)
        #expect(decoded.turns[1].item != decoded.items[5].id)
    }

    @Test func applyChoiceAndChatLineLinesEnforceUniqueIDs() {
        var t = ChatTranscript()
        t.apply(.choice(ChatChoice(id: "c1", stage: .look, question: "First")))
        t.apply(.choice(ChatChoice(id: "c1", stage: .motion, question: "Second")))
        #expect(t.items.count == 2)
        #expect(t.items[0].id != t.items[1].id)
        #expect(t.items[0].choice?.id == t.items[0].id)
        #expect(t.items[1].choice?.id == t.items[1].id)
        #expect(t.pendingChoice?.question == "Second")

        let items = [
            ChatItem(id: "dup", kind: .tool, text: "a", tool: "scene_get", ok: true),
            ChatItem(id: "n1", kind: .notice, text: "sep"),
            ChatItem(id: "dup", kind: .tool, text: "b", tool: "scene_get", ok: true),
            ChatItem(
                id: "cdup", kind: .choice, text: "Q1", choice: ChatChoice(id: "cdup", stage: .look, question: "Q1")),
            ChatItem(
                id: "cdup", kind: .choice, text: "Q2", choice: ChatChoice(id: "cdup", stage: .motion, question: "Q2")),
        ]
        let lines = ChatLine.lines(items, turns: [], running: false)
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test func chatControllerRestoresLastKindFromTranscriptOnReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-ctrl-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        ChatSettings.withOverrideURL(dir.appendingPathComponent("chat.json")) {
            ChatSettings.backend = .codex
            var t = ChatTranscript()
            t.cliSession = "hermes-ses-1"
            t.items.append(ChatItem(id: "u1", kind: .user, text: "Hello"))
            t.turns.append(ChatTurn(item: "u1", backend: .hermes, model: "claude-sonnet-5.5", started: Date()))

            let ctrl = ChatController(project: dir, transcript: t)
            ctrl.noteBackendSwitch()
            #expect(ctrl.transcript.cliSession == nil)
            #expect(ctrl.transcript.items.contains { $0.kind == .notice && $0.text.contains("Sharing a summary") })
        }
    }

    @Test func chatChoiceDefaultsMotionLoopWhenTimesOmitted() throws {
        let motionDefault = try ChatChoice.parse(
            id: "m1",
            input: [
                "stage": "motion", "question": "Which feel?",
                "options": [["id": "a", "title": "Smooth", "visual": ["scene": "m-a"]]],
            ])
        #expect(motionDefault.options.first?.visual?.loop == true)

        let motionExplicitFalse = try ChatChoice.parse(
            id: "m2",
            input: [
                "stage": "motion", "question": "Which feel?",
                "options": [["id": "a", "title": "Still", "visual": ["scene": "m-a", "loop": false]]],
            ])
        #expect(motionExplicitFalse.options.first?.visual?.loop == false)

        let motionWithTimes = try ChatChoice.parse(
            id: "m3",
            input: [
                "stage": "motion", "question": "Which feel?",
                "options": [["id": "a", "title": "Beats", "visual": ["scene": "m-a", "times": [0.2, 1.0]]]],
            ])
        #expect(motionWithTimes.options.first?.visual?.loop == false)
    }

    @Test func chatControllerQueuesChoiceAnswerWhileRunningAndRestoresOnClear() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-ans-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        ChatSettings.withOverrideURL(dir.appendingPathComponent("chat.json")) {
            ChatSettings.backend = .codex
            var t = ChatTranscript()
            let choice = ChatChoice(id: "c-brief", stage: .brief, question: "Looks right?")
            t.items.append(ChatItem(id: "u1", kind: .user, text: "Make intro"))
            t.apply(.choice(choice))
            #expect(t.pendingChoice?.id == "c-brief")

            let ctrl = ChatController(project: dir, transcript: t)
            ctrl.running = true
            ctrl.answer(choice, picked: [], comment: "")

            #expect(ctrl.transcript.pendingChoice == nil)
            #expect(ctrl.transcript.items.last?.choice?.answer == ChatChoice.Answer(picked: [], comment: ""))
            #expect(ctrl.pendingChoiceReply?.choiceID == "c-brief")
            #expect(ctrl.pendingChoiceReply?.text == "Brief: the user confirmed it as is.")

            ctrl.transcript.clearAnswer("c-brief")
            #expect(ctrl.transcript.pendingChoice?.id == "c-brief")
        }
    }
}
