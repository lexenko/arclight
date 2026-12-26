import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatChoiceEngineTests {
    private let ask: JSONValue = [
        "stage": "look", "question": "Which look?",
        "options": [
            ["id": "look-a", "title": "Neon grid", "note": "dark, cyan", "visual": ["scene": "look-a", "time": 0.5]],
            ["id": "look-b", "title": "Paper", "visual": ["scene": "look-b"]],
        ],
    ]

    @Test func updatePlanShowsProgressAndTheTurnGoesOn() async throws {
        let plan: JSONValue = [
            "goal": "Intro scene",
            "steps": [
                ["title": "Brief", "status": "done"], ["title": "Build", "status": "active"],
                ["title": "Check", "status": "pending"],
            ],
        ]
        let s = ScriptedChatStream([
            .success(chatReply([chatCall("p1", "update_plan", plan), chatCall("t1", "scene_get")], stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "Done."]], stop: "end_turn")),
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(s, tools)
        let recorder = ChatEventRecorder()
        try await b.send("make an intro", context: nil) { recorder.add($0) }
        #expect(tools.calls.map(\.0) == ["scene_get"])
        #expect(s.bodies.count == 2)
        let shown = recorder.events.compactMap { e -> ChatPlan? in
            if case .plan(let p) = e { return p } else { return nil }
        }
        #expect(shown.first?.steps.map(\.status) == [.done, .active, .pending])
        #expect(shown.first?.current?.title == "Build" && shown.first?.fraction == 0.5)
        var t = ChatTranscript()
        for e in recorder.events { t.apply(e) }
        #expect(t.plan?.goal == "Intro scene" && !t.items.contains { $0.tool == "update_plan" })
        let results = s.bodies[1]["messages"]?.array?.last?["content"]?.array ?? []
        #expect(results.first?["content"]?.string == ChatPlan.ack)
        #expect(throws: ChatPlanError.self) { _ = try ChatPlan.parse(["goal": "x", "steps": []]) }
    }

    @Test func newChatKeepsTheOldOneInTheHistory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "chat-hist-\(UUID().uuidString).arclight")
        defer { try? FileManager.default.removeItem(at: dir) }
        var t = ChatTranscript()
        t.items = [ChatItem(kind: .user, text: "Make a caterpillar scene\nwith 16 copies")]
        try t.save(project: dir)
        var second = ChatTranscript()
        second.items = [ChatItem(kind: .user, text: "Louder"), ChatItem(kind: .user, text: "Still louder")]
        second.name = "Sound pass"
        second.updated = Date().addingTimeInterval(60)
        try second.save(project: dir)
        let list = ChatIndex.load(project: dir).chats
        #expect(list.map(\.title) == ["Sound pass", "Make a caterpillar scene"] && list.map(\.messages) == [2, 1])
        #expect(ChatTranscript.load(t.id, project: dir)?.items.first?.text.hasPrefix("Make") == true)
        try ChatTranscript.delete(t.id, project: dir)
        #expect(ChatIndex.load(project: dir).chats.map(\.id) == [second.id])
    }

    @Test func aProjectsSingleOldChatBecomesOneOfItsChats() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "chat-old-\(UUID().uuidString).arclight")
        defer { try? FileManager.default.removeItem(at: dir) }
        var t = ChatTranscript()
        t.items = [ChatItem(kind: .user, text: "Hello")]
        let old = dir.appendingPathComponent(".arclight/chat.json")
        try JSONFile.write(t, to: old, encoder: JSONEncoder())
        let index = ChatIndex.load(project: dir)
        #expect(index.chats.map(\.id) == [t.id] && index.active == t.id)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(ChatTranscript.load(t.id, project: dir)?.items.count == 1)
    }

    @Test func failedPreviewCheckGoesBackToTheModelBeforeShowingTheCard() async throws {
        let stream = ScriptedChatStream([
            .success(chatReply([chatCall("broken", "ask_choice", ask)], stop: "tool_use")),
            .success(chatReply([chatCall("fixed", "ask_choice", ask)], stop: "tool_use")),
        ])
        let tools = ScriptedChatTools()
        tools.tools.append(MCPToolInfo(name: ChatChoice.toolName, description: "check", inputSchema: [:]))
        tools.rejectNextPreview = true
        let b = scriptedBackend(stream, tools)
        let recorder = ChatEventRecorder()
        try await b.send("show looks", context: nil) { recorder.add($0) }
        #expect(tools.calls.map(\.0) == ["ask_choice", "ask_choice"])
        let result = try #require(stream.bodies.last?["messages"]?.array?.last?["content"]?.array?.first)
        #expect(result["is_error"]?.bool == true)
        #expect(result["content"]?.string?.contains("Missing artwork") == true)
        #expect(APIChatBackend.unanswered(b.history) == ["fixed"])
        guard case .choice(let c)? = recorder.events.last else { Issue.record("no choice"); return }
        #expect(c.id == "fixed")
    }

    @Test(arguments: [true, false])
    func visualChoiceWaitsForTheModelToSeeItsRender(questionFirst: Bool) async throws {
        let render = chatCall("r", "render_frames")
        let premature = chatCall("early", "ask_choice", ask)
        let stream = ScriptedChatStream([
            .success(chatReply(questionFirst ? [premature, render] : [render, premature], stop: "tool_use")),
            .success(chatReply([chatCall("reviewed", "ask_choice", ask)], stop: "tool_use")),
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(stream, tools)
        let recorder = ChatEventRecorder()
        try await b.send("show looks", context: nil) { recorder.add($0) }
        #expect(tools.calls.map(\.0) == ["render_frames"])
        #expect(APIChatBackend.unanswered(b.history) == ["reviewed"])
        #expect(stream.bodies.count == 2)
        let results = try #require(stream.bodies.last?["messages"]?.array?.last?["content"]?.array)
        #expect(results.first { $0["tool_use_id"]?.string == "early" }?["is_error"]?.bool == true)
        let blocks = try #require(results.first { $0["tool_use_id"]?.string == "r" }?["content"]?.array)
        #expect(blocks.contains { $0["type"]?.string == "image" })
        guard case .choice(let c)? = recorder.events.last else { Issue.record("no choice"); return }
        #expect(c.id == "reviewed")
    }

    @Test func askChoiceStopsTheTurnAndTheAnswerBecomesItsResult() async throws {
        let s = ScriptedChatStream([
            .success(chatReply([chatCall("t1", "scene_get"), chatCall("c1", "ask_choice", ask)], stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "Building it."]], stop: "end_turn")),
        ])
        let tools = ScriptedChatTools()
        let b = scriptedBackend(s, tools)
        let recorder = ChatEventRecorder()
        try await b.send("make an intro", context: "<editor>x</editor>") { recorder.add($0) }
        #expect(tools.calls.map(\.0) == ["scene_get"])
        #expect(s.bodies.count == 1)
        guard case .choice(let c)? = recorder.events.last else { Issue.record("no choice event"); return }
        #expect(c.id == "c1" && c.stage == .look && c.options.map(\.id) == ["look-a", "look-b"])
        #expect(c.options[0].visual == ChatChoice.Visual(scene: "look-a", times: [0.5]))
        #expect(c.options[1].visual?.times == [0])
        #expect(APIChatBackend.unanswered(b.history) == ["c1"])
        let answer = c.resultText(.init(picked: ["look-b"], comment: "warmer"))
        try await b.send(answer, context: "<editor>y</editor>") { recorder.add($0) }
        let msgs = s.bodies[1]["messages"]?.array ?? []
        #expect(msgs.map { $0["role"]?.string ?? "" } == ["user", "assistant", "user"])
        let last = msgs[2]["content"]?.array ?? []
        #expect(last.map { $0["type"]?.string ?? "" } == ["tool_result", "tool_result", "text"])
        #expect(last[0]["tool_use_id"]?.string == "t1")
        #expect(last[1]["tool_use_id"]?.string == "c1")
        let selection = try #require(last[1]["content"]?.string)
        #expect(selection.contains("look-b (“Paper”) [scene look-b, t=0.0s]"))
        #expect(selection.hasSuffix("Their comment: warmer"))
        #expect(last[2]["text"]?.string == "<editor>y</editor>")
        #expect(APIChatBackend.unanswered(b.history).isEmpty)
        let names = s.bodies[0]["tools"]?.array?.compactMap { $0["name"]?.string } ?? []
        #expect(names.contains("ask_choice"))
    }

    @Test func aChoiceAloneAddsNoEmptyUserMessage() async throws {
        let s = ScriptedChatStream([
            .success(
                chatReply(
                    [chatCall("c1", "ask_choice", ["stage": "brief", "question": "OK?", "body": "6s, bold"])],
                    stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "ok"]], stop: "end_turn")),
        ])
        let b = scriptedBackend(s, ScriptedChatTools())
        try await b.send("go", context: nil) { _ in }
        #expect(b.history.last?["role"]?.string == "assistant")
        try await b.send("Brief: the user confirmed it as is.", context: nil) { _ in }
        let msgs = s.bodies[1]["messages"]?.array ?? []
        #expect(msgs.count == 3)
        #expect(msgs[2]["content"]?.array?.first?["tool_use_id"]?.string == "c1")
    }

    @Test func aBadQuestionGoesBackToTheModelAsAnError() async throws {
        let s = ScriptedChatStream([
            .success(
                chatReply([chatCall("c1", "ask_choice", ["stage": "colour", "question": "?"])], stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "sorry"]], stop: "end_turn")),
        ])
        let recorder = ChatEventRecorder()
        let b = scriptedBackend(s, ScriptedChatTools())
        try await b.send("go", context: nil) { recorder.add($0) }
        #expect(s.bodies.count == 2)
        #expect(!recorder.events.contains { if case .choice = $0 { return true } else { return false } })
        let r = s.bodies[1]["messages"]?.array?.last?["content"]?.array?.first
        #expect(r?["is_error"]?.bool == true)
        #expect(r?["content"]?.string?.contains("stage must be") == true)
    }

    @Test(arguments: ["before", "after", "validating"])
    func stoppingFinishesEveryResultWithoutPublishingAPendingChoice(_ moment: String) async throws {
        let read = chatCall("read", "scene_get")
        let question = chatCall("ask", "ask_choice", ask)
        let plan = chatCall(
            "plan", "update_plan",
            ["goal": "Work", "steps": [["title": "Inspect", "status": "active"]]])
        let tools = ScriptedChatTools()
        let calls: [JSONValue]
        switch moment {
        case "before": calls = [read, plan, question]
        case "after": calls = [question, read]
        default:
            tools.tools.append(MCPToolInfo(name: ChatChoice.toolName, description: "check", inputSchema: [:]))
            calls = [question]
        }
        tools.cancelOnCall = true
        let stream = ScriptedChatStream([.success(chatReply(calls, stop: "tool_use"))])
        let b = scriptedBackend(stream, tools)
        let events = ChatEventRecorder()
        let task = Task { try await b.send("go", context: nil) { events.add($0) } }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(tools.calls.count == 1)
        #expect(APIChatBackend.unanswered(b.history).isEmpty)
        let results = try #require(b.history.last?["content"]?.array)
        #expect(results.count == calls.count)
        #expect(results.first { $0["tool_use_id"] == "ask" }?["is_error"] == true)
        #expect(
            !events.events.contains {
                switch $0 {
                case .plan, .choice: true
                default: false
                }
            })
    }

    @Test func twoQuestionsAtOnceAskOnlyTheFirst() async throws {
        let s = ScriptedChatStream([
            .success(
                chatReply(
                    [
                        chatCall("c1", "ask_choice", ask),
                        chatCall("c2", "ask_choice", ["stage": "motion", "question": "?"]),
                    ],
                    stop: "tool_use")),
            .success(chatReply([["type": "text", "text": "ok"]], stop: "end_turn")),
        ])
        let recorder = ChatEventRecorder()
        let b = scriptedBackend(s, ScriptedChatTools())
        try await b.send("go", context: nil) { recorder.add($0) }
        guard case .choice(let c)? = recorder.events.last else { Issue.record("no choice"); return }
        #expect(c.id == "c1")
        #expect(APIChatBackend.unanswered(b.history) == ["c1"])
        try await b.send("Look: the user picked look-a (“Neon grid”).", context: nil) { _ in }
        let last = s.bodies[1]["messages"]?.array?.last?["content"]?.array ?? []
        #expect(Set(last.compactMap { $0["tool_use_id"]?.string }) == ["c1", "c2"])
    }
}

@Suite struct ChatChoiceTests {
    @Test func answersReadAsPlainSentences() throws {
        let brief = ChatChoice(id: "b", stage: .brief, question: "Right?", body: "x")
        #expect(brief.resultText(.init()) == "Brief: the user confirmed it as is.")
        #expect(brief.resultText(.init(comment: " shorter ")) == "Brief: the user wants changes: shorter")
        let look = try ChatChoice.parse(
            id: "l", input: ["stage": "look", "question": "Which?", "options": [["title": "One"], ["title": "Two"]]])
        #expect(look.options.map(\.id) == ["A", "B"])
        #expect(look.resultText(.init(picked: ["B"])) == "Look: the user picked B (“Two”).")
        #expect(
            look.resultText(.init(comment: "neither"))
                == "Look: the user picked none of the options. Their comment: neither")
        #expect(
            look.resultText(.init(comment: "red", typed: true)) == "Look: the user answered in their own words: red")
        #expect(throws: ChatChoiceError.self) {
            try ChatChoice.parse(
                id: "x",
                input: [
                    "stage": "look", "question": "?",
                    "options": [["id": "a", "title": "1"], ["id": "a", "title": "2"]],
                ])
        }
        #expect(throws: ChatChoiceError.self) {
            try ChatChoice.parse(
                id: "x", input: ["stage": "look", "question": "?", "options": [["title": "1", "visual": ["time": 1]]]])
        }
    }

    @Test func firstCutIsLocalToOneConversationAndOlderChatsKeepTheirSettings() throws {
        var chat = try JSONDecoder().decode(ChatTranscript.self, from: Data("{}".utf8))
        #expect(chat.firstCut == nil)
        chat.firstCut = true
        let reopened = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(chat))
        #expect(reopened.firstCut == true)
        #expect(ChatTranscript().firstCut == nil)
    }

    @Test func transcriptKeepsChoicesAndKnowsWhatIsWaiting() throws {
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "intro"))
        let c = ChatChoice(id: "c1", stage: .look, question: "Which?", options: [.init(id: "a", title: "A")])
        t.apply(.choice(c))
        #expect(t.pendingChoice?.id == "c1")
        let data = try JSONEncoder().encode(t)
        var back = try JSONDecoder().decode(ChatTranscript.self, from: data)
        #expect(back.items.last?.choice == c)
        #expect(back.pendingChoice?.id == "c1")
        back.answer("c1", .init(picked: ["a"]))
        #expect(back.pendingChoice == nil)
        #expect(back.items.last?.choice?.answer?.picked == ["a"])
        #expect(ChatPrompt.directionNote([.look, .motion]).contains("ask first: look, motion"))
        #expect(ChatPrompt.directionNote([]).contains("off"))
    }
}
