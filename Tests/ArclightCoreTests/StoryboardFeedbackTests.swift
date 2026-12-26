import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct StoryboardFeedbackTests {
    private let board = ChatChoice(
        id: "first", stage: .storyboard, question: "How does this flow?",
        options: [
            .init(id: "A", title: "Cold open", visual: .init(scene: "board-a", times: [0.5, 1.5, 3.25])),
            .init(id: "B", title: "Close up", visual: .init(scene: "board-b", times: [0.5, 1.5])),
        ])

    @Test func newWorldsRequestRemembersUnselectedPremisesAndRespectsTypedFeedback() {
        var card = board
        card.stage = .world
        card.options[0].note = "One signal echoes back."
        let action = ChoiceSubmission(card, picked: [], comment: "", hasNotes: false)
        #expect(action.enabled && !action.primary && action.title == "Try new worlds")
        let reply = card.resultText(.init(picked: [], comment: action.comment))
        #expect(reply.contains("One signal echoes back."))
        #expect(reply.contains("Close up"))
        #expect(reply.contains("different worlds"))
        #expect(!reply.contains("stage the decisive action"))
        let edit = ChoiceSubmission(card, picked: [], comment: "Keep the music", hasNotes: false)
        #expect(edit.primary && edit.comment == "Keep the music")
        #expect(ChoiceSubmission(card, picked: ["A"], comment: "", hasNotes: false).title == "Go with A")
    }

    @Test func sidebarAndViewerUseTheSameSubmissionRules() {
        func action(_ picked: [String], _ comment: String = "", notes: Bool = false) -> ChoiceSubmission {
            ChoiceSubmission(board, picked: picked, comment: comment, hasNotes: notes)
        }
        #expect(!action([], "  \n").enabled)
        #expect(action([]).title == "Pick one")
        #expect(action(["A"]).title == "Go with A")
        #expect(action([], "  New idea  ").comment == "New idea")
        #expect(action([], "New idea").title == "Send comment")
        #expect(action([], notes: true).enabled)
        #expect(action(["A"], notes: true).title == "Send feedback")
        var single = board
        single.options.removeLast()
        #expect(ChoiceSubmission(single, picked: ["A"], comment: "Edit", hasNotes: false).title == "Send changes")
        single.options = []
        let brief = ChoiceSubmission(single, picked: [], comment: "", hasNotes: false)
        #expect(brief.enabled && brief.title == "Looks right")
    }

    @Test func commentsStayWithTheirOptionAndFrameInStoryboardOrder() {
        let notes = ChoiceFrameNotes()
        notes.set("Less light", for: board, option: "B", beat: 1)
        notes.set("Hold this", for: board, option: "A", beat: 2)
        notes.set("Move label", for: board, option: "A", beat: 1)
        notes.set(" Move label left \n", for: board, option: "A", beat: 1)
        #expect(notes.text(for: board, option: "B", beat: 1) == "Less light")
        #expect(notes.text(for: board, option: "A", beat: 0).isEmpty)
        let sent = notes.notes(for: board)
        #expect(sent.map(\.text) == ["Move label left", "Hold this", "Less light"])
        let message = board.resultText(.init(comment: "Cooler colors", frameNotes: sent))
        #expect(message.contains("Overall feedback: Cooler colors"))
        #expect(message.contains("scene board-a · frame 2 · t=1.5s — Move label left"))
        #expect(message.contains("scene board-a · frame 3 · t=3.25s — Hold this"))
        #expect(message.contains("scene board-b · frame 2 · t=1.5s — Less light"))
        #expect(!message.contains("picked none"))
    }

    @Test func clearingNotesAndStartingANewBoard() {
        let notes = ChoiceFrameNotes()
        notes.set("Remove me", for: board, option: "A", beat: 0)
        notes.set("", for: board, option: "A", beat: 0)
        notes.set(" \n ", for: board, option: "A", beat: 1)
        notes.set("Invalid", for: board, option: "A", beat: 8)
        #expect(notes.notes(for: board).isEmpty)
        notes.set("First version", for: board, option: "A", beat: 0)
        var next = board
        next.id = "second"
        #expect(notes.text(for: next, option: "A", beat: 0).isEmpty)
        #expect(notes.notes(for: next).isEmpty)
        notes.set("Second version", for: next, option: "A", beat: 0)
        #expect(notes.notes(for: next).map(\.text) == ["Second version"])
    }

    @Test func queuedFeedbackSurvivesReopeningAndDoesNotApproveAPreselectedBoard() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: project) }
        try ChatSettings.withOverrideURL(project.appendingPathComponent("settings.json")) {
            ChatSettings.backend = .codex
            var single = board
            single.options.removeLast()
            var transcript = ChatTranscript()
            transcript.apply(.choice(single))
            let chat = ChatController(project: project, transcript: transcript)
            chat.running = true
            chat.frameNotes.set("Slow down", for: single, option: "A", beat: 2)
            chat.answer(single, picked: ["A"], comment: "")
            let reply = try #require(chat.pendingChoiceReply?.text)
            #expect(reply.contains("frame 3 · t=3.25s — Slow down"))
            #expect(!reply.contains("picked"))
            #expect(chat.persistence.retryAndFlush())
            let saved = try #require(ChatTranscript.load(transcript.id, project: project))
            let answered = try #require(saved.items.last?.choice)
            #expect(answered.answer?.picked.isEmpty == true)
            #expect(ChoiceFrameNotes().text(for: answered, option: "A", beat: 2) == "Slow down")
            #expect(saved.handoff(excluding: nil)?.contains("Slow down") == true)
            chat.transcript.clearAnswer(single.id)
            #expect(chat.frameNotes.notes(for: single).map(\.text) == ["Slow down"])
        }
    }

    @Test func olderAnswersAndTypedReplies() throws {
        let data = Data(#"{"picked":["A"],"comment":"","typed":false}"#.utf8)
        let answer = try JSONDecoder().decode(ChatChoice.Answer.self, from: data)
        #expect(answer.frameNotes == nil)
        #expect(board.resultText(answer) == "Storyboard: the user picked A (“Cold open”).")
        let typed = ChatChoice.Answer(
            comment: "More contrast", typed: true,
            frameNotes: [.init(optionID: "B", beat: 0, text: "Keep the outline")])
        #expect(board.resultText(typed).contains("More contrast"))
        #expect(board.resultText(typed).contains("scene board-b · frame 1 · t=0.5s — Keep the outline"))
    }

    @Test func reopeningFiltersStaleFrameNotesWithoutRewritingStoredAnswer() {
        var choice = board
        let notes: [ChatChoice.FrameNote] = [
            .init(optionID: "A", beat: Int.max, text: "Past the end"),
            .init(optionID: "B", beat: -1, text: "Before the start"),
            .init(optionID: "missing", beat: 0, text: "Missing option"),
            .init(optionID: "B", beat: 1, text: "Hold on this frame"),
        ]
        let answer = ChatChoice.Answer(frameNotes: notes)
        choice.answer = answer
        let reopened = ChoiceFrameNotes()
        #expect(reopened.notes(for: choice) == [notes[3]])
        #expect(reopened.text(for: choice, option: "A", beat: Int.max).isEmpty)
        #expect(reopened.text(for: choice, option: "B", beat: 1) == notes[3].text)
        #expect(choice.answer?.frameNotes == notes)
        #expect(choice.resultText(answer) == choice.resultText(.init(frameNotes: [notes[3]])))
    }

    @Test func choiceSelectionPreservesSavedIntentAndOrder() {
        var choice = board
        #expect(ChoiceSelection.initial(for: choice, answer: nil).isEmpty)
        #expect(ChoiceSelection.toggling("B", in: ["A"], for: choice) == ["B"])
        #expect(ChoiceSelection.toggling("B", in: ["B"], for: choice).isEmpty)
        choice.multiple = true
        #expect(ChoiceSelection.toggling("A", in: ["B"], for: choice) == ["B", "A"])
        #expect(ChoiceSelection.toggling("B", in: ["B", "A"], for: choice) == ["A"])
        #expect(ChoiceSelection.initial(for: choice, answer: .init(picked: ["B", "A"])) == ["B", "A"])
        choice.options.removeLast()
        #expect(ChoiceSelection.initial(for: choice, answer: nil) == ["A"])
        #expect(ChoiceSelection.initial(for: choice, answer: .init(comment: "Edit")).isEmpty)
        #expect(ChoiceSelection.toggling("A", in: ["A"], for: choice) == ["A"])
    }
}
