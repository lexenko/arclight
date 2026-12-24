import CoreGraphics
import Foundation
import Testing
import os

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@Suite(.serialized) struct CodexChatTests {
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ChatEvent] = []
        func add(_ e: ChatEvent) { lock.withLock { list.append(e) } }
        var events: [ChatEvent] { lock.withLock { list } }
    }

    @Test func modelCatalogReadsConfigAndCacheAndFallsBackCleanly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let missing = CodexModelCatalog.load(codexHome: dir.appendingPathComponent("absent"), environment: [:])
        #expect(missing.current == nil)
        #expect(missing.models == CodexModelCatalog.fallbackModels)
        #expect(CodexModelCatalog.shortName("gpt-5.3-codex-2026-02") == "GPT-5.3 Codex")
        #expect(CodexModelCatalog.contextWindow(for: "gpt-5.4") == 1_050_000)

        let toml = """
            # primary setting
            model_reasoning_effort = "medium"
            model = "gpt-5.3-codex" # active model

            [profiles.fast]
            model = "o3"
            """
        try Data(toml.utf8).write(to: dir.appendingPathComponent("config.toml"))

        let cache: JSONValue = [
            "models": [
                [
                    "slug": "gpt-5.4",
                    "display_name": "GPT-5.4",
                    "description": "Frontier model",
                    "context_window": 1_050_000,
                    "visibility": "list",
                ],
                [
                    "slug": "hidden-internal",
                    "display_name": "Hidden",
                    "visibility": "hide",
                ],
                [
                    "slug": "o3",
                    "display_name": "o3",
                    "description": "Reasoning",
                    "context_window": 200_000,
                    "visibility": "list",
                ],
            ]
        ]
        try JSONEncoder().encode(cache).write(to: dir.appendingPathComponent("models_cache.json"))

        let loaded = CodexModelCatalog.load(codexHome: dir, environment: [:])
        #expect(loaded.current == "gpt-5.3-codex")
        #expect(loaded.models.map(\.id) == ["gpt-5.3-codex", "gpt-5.4", "o3"])
        #expect(!loaded.models.contains { $0.id == "hidden-internal" })
        #expect(CodexModelCatalog.displayName(for: "gpt-5.4", in: loaded) == "GPT-5.4")
        #expect(CodexModelCatalog.contextWindow(for: "o3", in: loaded) == 200_000)
    }

    @Test func settingsAndLocatorSupportCodex() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        ChatSettings.withOverrideURL(dir.appendingPathComponent("chat.json")) {
            ChatSettings.backend = .codex
            ChatSettings.codexPath = "/usr/local/bin/codex"
            ChatSettings.codexModel = "  gpt-5.4 \n"
            #expect(ChatSettings.backend == .codex)
            #expect(ChatSettings.codexPath == "/usr/local/bin/codex")
            #expect(ChatSettings.codexModel == "gpt-5.4")
            ChatSettings.codexModel = "   "
            #expect(ChatSettings.codexModel == "")
            ChatSettings.codexPath = ""
            #expect(ChatSettings.codexPath == "")
        }

        let script = dir.appendingPathComponent("codex")
        let body = """
            #!/bin/sh
            echo "codex-cli 0.42.0"
            """
        try Data(body.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let located = CLILocator.locateCodex(custom: script.path)
        #expect(located == script)
        #expect(CLILocator.codexVersion(script) == "codex-cli 0.42.0")
        #expect(CLILocator.locateCodex(custom: dir.appendingPathComponent("missing").path) == nil)
    }

    @Test func backendBuildsExpectedArgumentsAndPrompts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-args-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let proj = dir.appendingPathComponent("My \"Spot\" Project.arclight")
        try FileManager.default.createDirectory(at: proj, withIntermediateDirectories: true)

        let img = try ChatAttachment.store(data: Data([0x89, 0x50, 0x4E, 0x47]), name: "ref.png", project: proj)
        let txt = try ChatAttachment.store(data: Data("title: Hello".utf8), name: "copy.txt", project: proj)
        let pdf = try ChatAttachment.store(data: Data("%PDF-1.4".utf8), name: "brief.pdf", project: proj)
        let bin = try ChatAttachment.store(data: Data([0, 1, 2, 0]), name: "clip.mov", project: proj)

        let backend = CodexChatBackend(
            executable: URL(fileURLWithPath: "/usr/local/bin/codex"),
            model: "gpt-5.4",
            effort: .high,
            projectPath: proj.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight",
            session: nil)

        let first = backend.arguments(resume: nil, images: [img.path], approveMCP: true)
        #expect(first.prefix(3) == ["exec", "--json", "--skip-git-repo-check"])
        #expect(first.contains("sandbox_mode=\"read-only\""))
        #expect(first.contains("model_reasoning_effort=\"high\""))
        #expect(first.contains { $0.contains("\"--native-image-gen\"") })
        #expect(first.contains("mcp_servers.arclight.enabled=true"))
        #expect(first.contains("mcp_servers.arclight.default_tools_approval_mode=\"approve\""))
        #expect(first.contains { $0.contains("My \\\"Spot\\\" Project.arclight") })
        #expect(first.suffix(5) == ["--model", "gpt-5.4", "--image", img.path, "-"])

        let resumed = backend.arguments(resume: "thread-99", images: [img.path], approveMCP: false)
        #expect(!resumed.contains { $0.contains("default_tools_approval_mode") })
        #expect(resumed.suffix(5) == ["resume", "--image", img.path, "thread-99", "-"])

        let built = CodexChatBackend.promptText(
            "Animate the hero", attachments: [img, txt, pdf, bin], context: "<editor>s1</editor>",
            systemPrompt: "SYSTEM GUIDE")
        #expect(built.images == [img.path])
        #expect(built.prompt.contains("<arclight_instructions>\nSYSTEM GUIDE\n</arclight_instructions>"))
        #expect(built.prompt.contains("<editor>s1</editor>"))
        #expect(built.prompt.contains("<file name=\"copy.txt\">\ntitle: Hello\n</file>"))
        #expect(built.prompt.contains("[Attached PDF file at \(pdf.path)]"))
        #expect(built.prompt.contains("clip.mov: \(bin.path) (not readable in the chat; import it to use it)"))
        #expect(built.prompt.contains("asset_import"))
        #expect(built.prompt.hasSuffix("Animate the hero"))
    }

    @Test func streamParserTranslatesCodexEventsToolsChoicesPlansImagesAndUsage() {
        var p = CodexStreamParser(model: "gpt-5.4", idScope: "")
        let pngB64 = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let lines = [
            #"{"type":"thread.started","thread_id":"th-123"}"#,
            #"{"type":"turn.started"}"#,
            #"{"type":"item.started","item":{"id":"r1","type":"reasoning","text":""}}"#,
            #"{"type":"item.updated","item":{"id":"r1","type":"reasoning","text":"Checking "}}"#,
            #"{"type":"item.completed","item":{"id":"r1","type":"reasoning","text":"Checking scene."}}"#,
            #"{"type":"item.started","item":{"id":"m1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__update_plan","arguments":{"goal":"Build","steps":[{"title":"Create","status":"active"}]},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"m1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__update_plan","arguments":{"goal":"Build","steps":[{"title":"Create","status":"active"}]},"status":"completed","result":{"content":[{"type":"text","text":"ok"}]}}}"#,
            #"{"type":"item.started","item":{"id":"m2","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__render_frames","arguments":{"scene":"main"},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"m2","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__render_frames","arguments":{"scene":"main"},"status":"completed","result":{"content":[{"type":"text","text":"Rendered frame 1"},{"type":"image","data":"\#(pngB64)","mime_type":"image/png"}]}}}"#,
            #"{"type":"item.started","item":{"id":"m3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Pick one","options":[{"id":"a","title":"Warm","visual":{"scene":"look-a","time":0.5}}]},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"m3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Pick one","options":[{"id":"a","title":"Warm","visual":{"scene":"look-a","time":0.5}}]},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}"#,
            #"{"type":"item.completed","item":{"id":"c1","type":"command_execution","command":"ls","aggregated_output":"main.json","exit_code":0,"status":"completed"}}"#,
            #"{"type":"item.completed","item":{"id":"w1","type":"web_search","query":"motion curves"}}"#,
            #"{"type":"item.completed","item":{"id":"f1","type":"file_change","changes":[{"path":"notes.txt","kind":"update"}],"status":"completed"}}"#,
            #"{"type":"item.completed","item":{"id":"t1","type":"todo_list","items":[{"text":"Step A","completed":true},{"text":"Step B","completed":false}]}}"#,
            #"{"type":"item.updated","item":{"id":"a1","type":"agent_message","text":"All "}}"#,
            #"{"type":"item.completed","item":{"id":"a1","type":"agent_message","text":"All done."}}"#,
            #"{"type":"turn.completed","usage":{"input_tokens":10000,"cached_input_tokens":7500,"output_tokens":400}}"#,
        ]

        let events = lines.flatMap { p.feed(Data($0.utf8)) }
        #expect(p.sessionId == "th-123")
        #expect(p.error == nil)
        #expect(events.contains(.thinking("")))
        #expect(events.contains(.thinking("Checking ")))
        #expect(events.contains(.thinking("scene.")))
        #expect(events.contains(.toolStart(id: "m2", name: "render_frames", input: #"{"scene":"main"}"#)))
        #expect(
            events.contains(
                .toolEnd(id: "m2", ok: true, summary: "Rendered frame 1", image: Data([0x89, 0x50, 0x4E, 0x47]))))
        #expect(
            events.contains {
                if case .choice(let c) = $0 { return c.id == "m3" && c.stage == .look }; return false
            })
        #expect(events.contains(.toolStart(id: "c1", name: "terminal", input: #"{"command":"ls"}"#)))
        #expect(events.contains(.toolEnd(id: "c1", ok: true, summary: "main.json", image: nil)))
        #expect(events.contains(.toolStart(id: "w1", name: "web_search", input: #"{"query":"motion curves"}"#)))
        #expect(events.contains(.toolEnd(id: "w1", ok: true, summary: "motion curves", image: nil)))
        #expect(events.contains(.toolStart(id: "f1", name: "patch", input: #"{"paths":["notes.txt"]}"#)))
        #expect(events.contains(.toolEnd(id: "f1", ok: true, summary: "update: notes.txt", image: nil)))
        #expect(
            events.contains {
                if case .plan(let pl) = $0, pl.steps.count == 2 {
                    return pl.steps[0].status == .done && pl.steps[1].status == .active
                }
                return false
            })
        #expect(events.contains(.text("All ")))
        #expect(events.contains(.text("done.")))
        #expect(
            events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-5.4",
                        tokens: ChatTokens(input: 2500, output: 400, cacheRead: 7500),
                        contextWindow: 1_050_000))))
    }

    @Test func streamParserCapturesErrorsNoticesAndFailedChoices() {
        var p = CodexStreamParser(idScope: "")
        let notices = p.feed(Data(#"{"type":"error","message":"Reconnecting... 1/5"}"#.utf8))
        #expect(notices == [.notice("Reconnecting... 1/5")])
        #expect(p.error == nil)

        let fail = p.feed(Data(#"{"type":"turn.failed","error":{"message":"Quota exceeded"}}"#.utf8))
        #expect(fail.isEmpty)
        #expect(p.error == "Quota exceeded")

        let choiceStart =
            #"{"type":"item.started","item":{"id":"ch-bad","type":"mcp_tool_call","tool":"ask_choice","arguments":{"stage":"brief","question":"Go?"},"status":"in_progress"}}"#
        let choiceErr =
            #"{"type":"item.completed","item":{"id":"ch-bad","type":"mcp_tool_call","tool":"ask_choice","status":"failed","error":{"message":"approval policy is never"}}}"#
        _ = p.feed(Data(choiceStart.utf8))
        let ev = p.feed(Data(choiceErr.utf8))
        #expect(
            ev == [
                .toolStart(id: "ch-bad", name: "ask_choice", input: #"{"question":"Go?","stage":"brief"}"#),
                .toolEnd(id: "ch-bad", ok: false, summary: "approval policy is never", image: nil),
            ])
    }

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

        let c1 = Collector()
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

        let c2 = Collector()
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

    @Test func multiTurnCodexItemAndChoiceIDsStayUniqueAcrossResumes() throws {
        var transcript = ChatTranscript()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        func feedTurn(events lines: [String], at date: Date) {
            var parser = CodexStreamParser(model: "gpt-5.4")
            for line in lines {
                for ev in parser.feed(Data(line.utf8), now: date) {
                    transcript.apply(ev, now: date)
                }
            }
        }

        let u1 = ChatItem(id: "u1", kind: .user, text: "Start", created: t0)
        transcript.items.append(u1)
        transcript.beginTurn(item: u1.id, backend: .codex, model: "gpt-5.4", now: t0)
        feedTurn(
            events: [
                #"{"type":"thread.started","thread_id":"th-1"}"#,
                #"{"type":"turn.started"}"#,
                #"{"type":"item.started","item":{"id":"item_3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"in_progress"}}"#,
                #"{"type":"item.completed","item":{"id":"item_3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"completed","result":{"content":[{"type":"text","text":"ok"}]}}}"#,
                #"{"type":"item.started","item":{"id":"item_8","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Which look?","options":[{"id":"a","title":"Ink"}]},"status":"in_progress"}}"#,
                #"{"type":"item.completed","item":{"id":"item_8","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"look","question":"Which look?","options":[{"id":"a","title":"Ink"}]},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}"#,
                #"{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":5}}"#,
            ],
            at: t0.addingTimeInterval(1))
        transcript.endTurn(.done, now: t0.addingTimeInterval(2))

        let firstChoice = try #require(transcript.pendingChoice)
        transcript.answer(firstChoice.id, ChatChoice.Answer(picked: ["a"]))

        let t1 = t0.addingTimeInterval(10)
        transcript.beginTurn(item: firstChoice.id, backend: .codex, model: "gpt-5.4", now: t1)
        feedTurn(
            events: [
                #"{"type":"thread.started","thread_id":"th-1"}"#,
                #"{"type":"turn.started"}"#,
                #"{"type":"item.started","item":{"id":"item_3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"in_progress"}}"#,
                #"{"type":"item.completed","item":{"id":"item_3","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__scene_get","arguments":{"scene":"s1"},"status":"completed","result":{"content":[{"type":"text","text":"ok"}]}}}"#,
                #"{"type":"item.started","item":{"id":"item_8","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"motion","question":"Which motion?","options":[{"id":"m1","title":"Glide"}]},"status":"in_progress"}}"#,
                #"{"type":"item.completed","item":{"id":"item_8","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"motion","question":"Which motion?","options":[{"id":"m1","title":"Glide"}]},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}"#,
                #"{"type":"turn.completed","usage":{"input_tokens":20,"output_tokens":10}}"#,
            ],
            at: t1.addingTimeInterval(1))
        transcript.endTurn(.done, now: t1.addingTimeInterval(2))

        #expect(Set(transcript.items.map(\.id)).count == transcript.items.count)
        let tools = transcript.items.filter { $0.kind == .tool }
        #expect(tools.count == 2)
        #expect(tools.allSatisfy { $0.ok == true })
        let choices = transcript.items.filter { $0.kind == .choice }
        #expect(choices.count == 2)
        #expect(choices[0].id != choices[1].id)
        #expect(transcript.pendingChoice?.id == choices[1].id)
        #expect(transcript.pendingChoice?.question == "Which motion?")

        let lines = ChatLine.lines(transcript.items, turns: transcript.turns, running: false, now: t1)
        #expect(Set(lines.map(\.id)).count == lines.count)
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

        let c1 = Collector()
        try await backend.send("Turn 1", attachments: [], context: nil) { c1.add($0) }
        let c2 = Collector()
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

    @Test func streamParserHandlesEmptyStartedArgumentsBeforeCompletedArguments() {
        var p = CodexStreamParser()
        let lines = [
            #"{"type":"turn.started"}"#,
            #"{"type":"item.started","item":{"id":"p1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__update_plan","arguments":{},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"p1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__update_plan","arguments":{"goal":"Animate","steps":[{"title":"Brief","status":"active"}]},"status":"completed","result":{"content":[{"type":"text","text":"ok"}]}}}"#,
            #"{"type":"item.started","item":{"id":"c1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{},"status":"in_progress"}}"#,
            #"{"type":"item.completed","item":{"id":"c1","type":"mcp_tool_call","server":"arclight","tool":"mcp__arclight__ask_choice","arguments":{"stage":"brief","question":"Ready?"},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}"#,
        ]
        let events = lines.flatMap { p.feed(Data($0.utf8)) }
        #expect(
            events.contains {
                if case .plan(let pl) = $0 { return pl.goal == "Animate" }; return false
            })
        #expect(
            events.contains {
                if case .choice(let ch) = $0 { return ch.question == "Ready?" }; return false
            })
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

    private final class BundleAnchor {}

    @Test func mcpServerIncludesToolAnnotationsForChatAndExternalModes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-mcp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let proj = dir.appendingPathComponent("demo.arclight")
        _ = try ProjectStore.create(at: proj, name: "demo")

        let bin = URL(fileURLWithPath: Bundle(for: BundleAnchor.self).bundlePath)
            .deletingLastPathComponent().appendingPathComponent("arclight")
        try #require(FileManager.default.isExecutableFile(atPath: bin.path), "arclight binary missing next to tests")

        func listTools(chat: Bool) throws -> [JSONValue] {
            let inURL = dir.appendingPathComponent(chat ? "in-chat.jsonl" : "in-ext.jsonl")
            let outURL = dir.appendingPathComponent(chat ? "out-chat.txt" : "out-ext.txt")
            let input = """
                {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}
                {"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
                """
            try input.write(to: inURL, atomically: true, encoding: .utf8)
            FileManager.default.createFile(atPath: outURL.path, contents: nil)
            let p = Process()
            p.executableURL = bin
            p.arguments = ["mcp", "--project", proj.path] + (chat ? ["--chat"] : [])
            var env = ProcessInfo.processInfo.environment
            env["ARCLIGHT_PRESENCE_DIR"] = dir.appendingPathComponent("presence").path
            p.environment = env
            p.standardInput = try FileHandle(forReadingFrom: inURL)
            p.standardOutput = try FileHandle(forWritingTo: outURL)
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            #expect(p.terminationStatus == 0)
            let out = try String(contentsOf: outURL, encoding: .utf8)
            let resp = try #require(
                out.split(separator: "\n").compactMap {
                    try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8))
                }.first { $0["id"]?.double == 2 })
            return try #require(resp["result"]?["tools"]?.array)
        }

        let chatTools = try listTools(chat: true)
        #expect(!chatTools.isEmpty)
        for t in chatTools {
            let ann = try #require(t["annotations"]?.object)
            #expect(ann["destructiveHint"]?.bool == false)
            #expect(ann["openWorldHint"]?.bool == false)
        }

        let extTools = try listTools(chat: false)
        let sceneGet = try #require(extTools.first { $0["name"]?.string == "scene_get" })
        let sceneCreate = try #require(extTools.first { $0["name"]?.string == "scene_create" })
        #expect(sceneGet["annotations"]?["readOnlyHint"]?.bool == true)
        #expect(sceneGet["annotations"]?["destructiveHint"]?.bool == false)
        #expect(sceneCreate["annotations"]?["readOnlyHint"]?.bool == false)
        #expect(sceneCreate["annotations"]?["destructiveHint"]?.bool == true)
        #expect(sceneCreate["annotations"]?["openWorldHint"]?.bool == false)
    }

    @Test func streamParserComputesUsageDeltasAcrossRestartsAndFallsBack() {
        var p1 = CodexStreamParser(model: "gpt-6.3-astra", contextWindow: 272_000)
        _ = p1.feed(Data(#"{"type":"turn.started"}"#.utf8))
        let e1 = p1.feed(
            Data(
                #"{"type":"turn.completed","usage":{"input_tokens":1000,"cached_input_tokens":600,"output_tokens":150}}"#
                    .utf8))
        #expect(
            e1 == [
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 400, output: 150, cacheRead: 600),
                        contextWindow: 272_000))
            ])
        #expect(p1.lastSessionTokens == ChatTokens(input: 400, output: 150, cacheRead: 600))

        var p2 = CodexStreamParser(
            model: "gpt-6.3-astra", contextWindow: 272_000, priorSessionTokens: p1.lastSessionTokens)
        _ = p2.feed(Data(#"{"type":"turn.started"}"#.utf8))
        let e2 = p2.feed(
            Data(
                #"{"type":"turn.completed","usage":{"input_tokens":1500,"cached_input_tokens":900,"output_tokens":210}}"#
                    .utf8))
        #expect(
            e2 == [
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 200, output: 60, cacheRead: 300),
                        contextWindow: 272_000))
            ])

        var p3 = CodexStreamParser(
            model: "gpt-6.3-astra", contextWindow: 272_000,
            priorSessionTokens: ChatTokens(input: 500, output: 300, cacheRead: 1000))
        _ = p3.feed(Data(#"{"type":"turn.started"}"#.utf8))
        let e3 = p3.feed(
            Data(
                #"{"type":"turn.completed","usage":{"input_tokens":400,"cached_input_tokens":100,"output_tokens":50}}"#
                    .utf8))
        #expect(
            e3 == [
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 300, output: 50, cacheRead: 100),
                        contextWindow: 272_000))
            ])
    }

    @Test func backendResolvesContextWindowFromModelsCacheJSON() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-ctx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try Data("model = \"gpt-6.2-sol\"\n".utf8).write(to: dir.appendingPathComponent("config.toml"))
        let cache: JSONValue = [
            "models": [
                [
                    "slug": "gpt-6.3-astra",
                    "display_name": "GPT-6.3-Astra",
                    "context_window": 272_000,
                    "visibility": "list",
                ],
                [
                    "slug": "gpt-6.2-sol",
                    "display_name": "GPT-6.2-Sol",
                    "context_window": 500_000,
                    "visibility": "list",
                ],
            ]
        ]
        try JSONEncoder().encode(cache).write(to: dir.appendingPathComponent("models_cache.json"))

        let catalog = CodexModelCatalog.load(codexHome: dir, environment: [:])
        #expect(CodexModelCatalog.contextWindow(for: "gpt-6.3-astra", in: catalog) == 272_000)
        #expect(CodexModelCatalog.contextWindow(for: "gpt-6.2-sol", in: catalog) == 500_000)

        let mock = dir.appendingPathComponent("mock-codex")
        let countFile = dir.appendingPathComponent("turn-count")
        let script = """
            #!/bin/sh
            cat >/dev/null
            COUNT_FILE="\(countFile.path)"
            N=0
            if [ -f "$COUNT_FILE" ]; then N=$(cat "$COUNT_FILE"); fi
            N=$((N + 1))
            echo "$N" > "$COUNT_FILE"
            echo '{"type":"thread.started","thread_id":"th-ctx"}'
            echo '{"type":"turn.started"}'
            if [ "$N" -eq 1 ]; then
              echo '{"type":"turn.completed","usage":{"input_tokens":1000,"cached_input_tokens":200,"output_tokens":50}}'
            else
              echo '{"type":"turn.completed","usage":{"input_tokens":1600,"cached_input_tokens":500,"output_tokens":90}}'
            fi
            """
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, model: "gpt-6.3-astra", effort: .medium, projectPath: dir.path,
            serverCommand: "/Applications/Arclight.app/Contents/MacOS/arclight", session: nil, catalog: catalog)

        let c1 = Collector()
        try await backend.send("One", attachments: [], context: nil) { c1.add($0) }
        #expect(
            c1.events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 800, output: 50, cacheRead: 200),
                        contextWindow: 272_000))))

        let c2 = Collector()
        try await backend.send("Two", attachments: [], context: nil) { c2.add($0) }
        #expect(
            c2.events.contains(
                .usage(
                    ChatUsage(
                        scope: .turn, model: "gpt-6.3-astra",
                        tokens: ChatTokens(input: 300, output: 40, cacheRead: 300),
                        contextWindow: 272_000))))
    }

    @Test func streamParserFiltersHookTimeoutNoticesAndKeepsRealNotices() {
        var p = CodexStreamParser()
        let clamped = p.feed(
            Data(
                #"{"type":"item.completed","item":{"id":"e1","type":"error","message":"clamping SessionEnd hook timeout to 3s in /Users/example/.codex/plugins/cache/vercel/0.56.0/hooks/hooks.json"}}"#
                    .utf8))
        #expect(clamped.isEmpty)

        let real = p.feed(
            Data(
                #"{"type":"item.completed","item":{"id":"e2","type":"error","message":"Rate limit warning: slow down"}}"#
                    .utf8))
        #expect(real == [.notice("Rate limit warning: slow down")])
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

    private final class MockImageURLProtocol: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var pngData: Data = Data()

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            let url = request.url!
            let s = url.absoluteString
            func reply(_ code: Int, _ body: Data, _ type: String = "application/json") {
                client?.urlProtocol(
                    self,
                    didReceive: HTTPURLResponse(
                        url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": type])!,
                    cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }
            if s.hasSuffix("/status") {
                reply(200, Data(#"{"status":"COMPLETED"}"#.utf8))
            } else if s.hasSuffix("/r1") {
                reply(200, Data(#"{"images":[{"url":"https://cdn.test/img.png","content_type":"image/png"}]}"#.utf8))
            } else if s.hasSuffix("img.png") {
                reply(200, Self.pngData, "image/png")
            } else if s.contains("generation") {
                reply(
                    200,
                    Data(
                        #"{"output":{"choices":[{"message":{"content":[{"image":"https://cdn.test/img.png"}]}}]}}"#
                            .utf8))
            } else {
                reply(
                    200,
                    Data(
                        #"{"request_id":"r1","status_url":"https://queue.test/fal/requests/r1/status","response_url":"https://queue.test/fal/requests/r1"}"#
                            .utf8))
            }
        }
    }

    @Test func streamParserTranslatesNativeCodexImageGenerationEvents() {
        var p = CodexStreamParser(idScope: "")
        let ext = p.feed(
            Data(
                #"{"type":"item.completed","item":{"id":"ext1","type":"Extension","kind":"image_gen.generation","status":"completed","revisedPrompt":"Dark woodcut","savedPath":"/tmp/gen/woodcut.png"}}"#
                    .utf8))
        #expect(
            ext == [
                .toolStart(id: "ext1", name: "image_generate", input: #"{"prompt":"Dark woodcut"}"#),
                .toolEnd(id: "ext1", ok: true, summary: "Codex image_gen → woodcut.png", image: nil),
            ])

        let direct = p.feed(
            Data(
                #"{"type":"item.completed","item":{"id":"ig1","type":"image_generation_call","status":"completed","revised_prompt":"Engraved skull"}}"#
                    .utf8))
        #expect(
            direct == [
                .toolStart(id: "ig1", name: "image_generate", input: #"{"prompt":"Engraved skull"}"#),
                .toolEnd(id: "ig1", ok: true, summary: "Codex image_gen", image: nil),
            ])
    }

    @Test func paidFalConfirmationGateAndCodexBuiltinPreference() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("codex-gate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let proj = dir.appendingPathComponent("gate.arclight")
        _ = try ProjectStore.create(at: proj, name: "gate")

        let ctx = ImageData.context(16, 16)!
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        MockImageURLProtocol.pngData = ImageData.png(ctx.makeImage()!)!

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockImageURLProtocol.self]
        let session = URLSession(configuration: cfg)

        try ImageSettings.withOverrideURL(dir.appendingPathComponent("img.json")) {

            #expect(ImageModelList.label(ModelCatalog.codexBuiltin) == "Codex built-in")
            #expect(KeychainStore.imageProvider(model: ModelCatalog.codexBuiltin) == nil)

            let server = MCPServer(projectPath: proj.path, chat: true, nativeImageGen: true)
            func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
                let tool = try #require(server.tools.first { $0.name == name })
                return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
            }

            let status = try run("image_status", [:])
            #expect(status.contains("Codex's native image_gen tool"))
            #expect(status.contains("paid fal.ai policy: confirmation required"))

            var fal = FalProvider(
                key: "k-test", session: session, base: URL(string: "https://queue.test")!)
            fal.poll = 0.01
            server.imageProviderOverride = fal
            let approvals = OSAllocatedUnfairLock(initialState: 0)
            server.authorization.approve = { request in
                #expect(request.operation == "image_generate")
                return approvals.withLock {
                    $0 += 1; return $0 == 3
                }
            }
            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "test", "confirm_paid": true])
            }

            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "woodcut portrait"])
            }
            let confirmed = try run("image_generate", ["prompt": "woodcut portrait", "confirm_paid": true])
            #expect(confirmed.contains("asset gen-woodcut-portrait.png"))

            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "second portrait"])
            }
            #expect(approvals.withLock { $0 } == 4)

            server.imageProviderOverride = AlibabaImageProvider(
                key: "ali-k", baseURL: "https://ali.test", session: session)
            let ali = try run("image_generate", ["prompt": "alibaba ink"])
            #expect(ali.contains("asset gen-alibaba-ink.png"))

            var m = ImageSettings.models
            m.generate = ModelCatalog.codexBuiltin
            ImageSettings.models = m
            #expect(throws: (any Error).self) {
                try run("image_generate", ["prompt": "blocked by builtin pref"])
            }
        }
    }
}
