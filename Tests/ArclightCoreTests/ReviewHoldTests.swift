import Foundation
import Testing

@testable import ArclightCore

@Suite struct ReviewHoldTests {
    private func reload(_ transcript: ChatTranscript) throws -> ChatTranscript {
        try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(transcript.boundedForPersistence()))
    }

    @Test func revisedStoryboardRetainsOriginalScriptAfterRetryAndAnswer() throws {
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "Start as a race against time."))
        chat.apply(
            .choice(.init(id: "brief", stage: .brief, question: "Ready?", body: "Only reveal the clock at the end.")))
        chat.answer("brief", .init(picked: ["yes"]))
        for reason in [ReviewHold.Reason.unavailable, .missingReplacement] {
            let hold = ReviewHold(stage: .storyboard, reason: reason, draft: nil, feedback: "Private finding")
            chat.apply(.reviewHeld(hold))
            chat.items.append(.init(kind: .user, text: hold.retryRequest))
        }
        chat.apply(.choice(.init(id: "board", stage: .storyboard, question: "Ready?")))
        chat.answer("board", .init(comment: "Keep the wide shot."))
        chat = try reload(chat)
        #expect(
            chat.visualBrief == "Start as a race against time.\nOnly reveal the clock at the end.\nKeep the wide shot.")
        chat.items.append(.init(kind: .user, text: "Make a separate title."))
        #expect(chat.visualBrief == "Make a separate title.")
    }

    @Test func legacyRejectionSurvivesFalseStatusAndRetry() throws {
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "Unrelated earlier task"))
        chat.items.append(.init(kind: .user, text: "Show the signal moving."))
        chat.apply(.choice(.init(id: "brief", stage: .brief, question: "Ready?", body: "One continuous shot.")))
        chat.answer("brief", .init(picked: ["yes"]))
        chat.apply(.toolStart(id: "check", name: "visual_review", input: "Look"))
        chat.apply(.toolEnd(id: "check", ok: false, summary: "Signal vanishes at 1s.", image: nil))
        chat.apply(.notice("The revised draft did not pass art review. It is saved for another pass."))
        chat.items.append(.init(kind: .user, text: "Why are you stuck?"))
        chat.apply(.text("Waiting for A or B."))
        chat = try reload(chat)
        let hold = try #require(chat.pendingReview)
        #expect(hold.stage == .look)
        #expect(hold.draft == nil)
        #expect(hold.needsRevision)
        #expect(hold.context.contains("Signal vanishes at 1s."))
        #expect(hold.context.contains("No choice was presented"))
        #expect(chat.pendingChoice == nil)
        chat.items.append(.init(kind: .user, text: hold.retryRequest))
        #expect(chat.visualBrief.contains("Show the signal moving."))
        #expect(chat.visualBrief.contains("One continuous shot."))
        #expect(!chat.visualBrief.contains("Unrelated"))
        #expect(!chat.visualBrief.contains(hold.retryRequest))
        #expect(!chat.visualBrief.contains("A or B"))
        #expect(!chat.visualBrief.contains("vanishes"))
        chat.apply(.choice(.init(id: "pick", stage: .look, question: "Choose")))
        chat = try reload(chat)
        #expect(chat.pendingReview == nil)
        #expect(chat.pendingChoice?.id == "pick")
    }

    @Test func heldLoopIsNeverAnAnswerableCardAndDismissalPersists() throws {
        let draft = ChatChoice(
            id: "draft", stage: .look, question: "Which?",
            options: [.init(id: "a", title: "A", visual: .init(scene: "orbit", times: [0.5, 1, 2], loop: true))])
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "Follow an orbit."))
        chat.apply(.reviewHeld(.init(stage: .look, reason: .rejected, draft: draft, feedback: "Old note")))
        chat.items.append(.init(kind: .user, text: "Try again with a slower orbit."))
        chat.apply(.reviewHeld(.init(stage: .look, reason: .unavailable, draft: draft, feedback: "")))
        chat = try reload(chat)
        let hold = try #require(chat.pendingReview)
        #expect(hold.draft == draft)
        #expect(hold.context.contains("orbit"))
        #expect(!hold.context.contains("Old note"))
        #expect(!hold.needsRevision)
        #expect(chat.pendingChoice == nil)
        #expect(chat.visualBrief.contains("Follow an orbit."))
        #expect(chat.visualBrief.contains("slower"))
        chat.dismissReview()
        chat = try reload(chat)
        #expect(chat.pendingReview == nil)
        #expect(chat.pendingChoice == nil)
        chat.items.append(.init(kind: .user, text: "Change the title."))
        #expect(chat.visualBrief == "Change the title.")
    }

    @Test func copiedReviewTextCannotCreateAHold() throws {
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "The revised draft did not pass art review."))
        chat.apply(.notice("The revised draft did not pass art review."))
        #expect(try reload(chat).pendingReview == nil)
    }
}
