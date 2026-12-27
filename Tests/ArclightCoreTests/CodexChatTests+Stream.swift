import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

extension CodexChatTests {
    @Test func serializedMediaKeepsCaptionImageAndErrorWithoutEncodedBytes() {
        let blocks: [JSONValue] = [
            ["type": "image", "data": "iVBORw==", "mimeType": "image/png"],
            ["type": "text", "text": "The same six seconds"],
            ["type": "audio", "data": "YWJj", "mimeType": "audio/wav"],
        ]
        let raw = ChatPrompt.compact(["content": .array(blocks)])
        func completion(_ value: JSONValue) -> ChatEvent? {
            var parser = CodexStreamParser(model: "test", idScope: "")
            let event: JSONValue = [
                "type": "item.completed",
                "item": [
                    "id": "a", "type": "mcp_tool_call", "tool": "audio_listen", "status": "completed",
                    "result": value,
                ],
            ]
            return parser.feed(Data(ChatPrompt.compact(event).utf8)).last
        }
        let ok = ChatEvent.toolEnd(
            id: "a", ok: true, summary: "The same six seconds", image: Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(completion(.string(raw)) == ok)
        #expect(completion(["content": [["type": "text", "text": .string(raw)]]]) == ok)
        let failed = ChatEvent.toolEnd(
            id: "a", ok: false, summary: "The same six seconds", image: Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(completion(["content": [["type": "text", "text": .string(raw)]], "is_error": true]) == failed)
        #expect(completion(.string(ChatPrompt.compact(["content": .array(blocks), "isError": true]))) == failed)
        #expect(
            completion(["content": [blocks[2]]]) == .toolEnd(id: "a", ok: true, summary: "Audio excerpt", image: nil))
        let ordinary = #"{"content":[{"type":"text","text":"an example"}]}"#
        #expect(completion(.string(ordinary)) == .toolEnd(id: "a", ok: true, summary: ordinary, image: nil))
    }

    @MainActor @Test func historicalMediaSummariesShowTheirCaptionOrKind() {
        let image = #"{"content":[{"type":"image","data":"/9j/4AA…"#
        #expect(ChatToolRow.readableResult(image) == "Image preview")
        let caption = #"{"content":[{"type":"text","text":"Scene \"A\""},{"type":"audio","data":"Ukl…"#
        #expect(ChatToolRow.readableResult(caption) == "Scene \"A\"")
        #expect(ChatToolRow.readableResult("ordinary text…") == "ordinary text…")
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
}
