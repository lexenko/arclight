import Foundation
import Testing

@testable import ArclightCore

@Suite struct DirectorRequestTests {
    @Test func heldReviewKeepsWorldAndUsesRecordedAudioMeaningAtTheRightTurn() throws {
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "Start in the station."))
        chat.items.append(.init(kind: .assistant, text: "Private answer"))
        let world = ChatChoice.Option(
            id: "m", title: "Terminal", note: "Dawn", tags: ["steel", "mist"],
            visual: .init(scene: "hall", times: [0.1, 1.2]), sound: .init(clip: AudioRef(src: "bell.wav")))
        chat.apply(.choice(.init(id: "world", stage: .world, question: "Where?", options: [world])))
        chat.answer(
            "world",
            .init(
                picked: ["m"], comment: "Quieter",
                frameNotes: [
                    .init(optionID: "m", beat: 1, text: "Hold wide.")
                ]))
        let hold = ReviewHold(stage: .storyboard, reason: .unavailable, draft: nil, feedback: "Private review")
        chat.apply(.reviewHeld(hold))
        chat.items.append(.init(kind: .user, text: hold.retryRequest))
        var item = ChatItem(kind: .user, text: "No music")
        let missing = try #require(BriefPromise.resolveNegation(item.text, against: AudioSceneState()))
        item.audioFeedback = missing
        chat.items.append(item)

        let request = DirectorRequest(transcript: chat)
        #expect(
            request.brief == """
                Start in the station.
                World: Terminal (steel, mist) — Dawn [scene hall at 0.1, 1.2s · motif bell.wav]
                Quieter
                Option m, frame 2: Hold wide.
                No music
                """)
        #expect(request.pickedWorlds == [world])
        #expect(request.userTurns == ["Start in the station.", "Quieter", "No music"])
        #expect(request.resolutionsByTurn == [2: missing])
        let result = BriefPromise.extract(from: chat, currentAudio: AudioSceneState(roles: ["music"]))
        #expect(result.expectsMusic && !result.explicitSilence)
        #expect(result.negativeResolutions == [missing])
        #expect(result.promises.first { $0.kind == .music }?.source == "user feedback #2")

        chat.apply(.choice(.init(id: "card", stage: .storyboard, question: "Approve?")))
        chat.items.append(.init(kind: .user, text: "Another assignment"))
        let next = DirectorRequest(transcript: chat)
        #expect(next.brief == "Another assignment")
        #expect(next.resolutionsByTurn == [2: missing])
        #expect(next.userTurns.last == next.brief)
    }

    @Test func styleIsAppliedAfterClippingTheOpeningAndLatestNotes() {
        var chat = ChatTranscript()
        chat.items.append(.init(kind: .user, text: "Premise" + String(repeating: "x", count: 3100)))
        chat.apply(.reviewHeld(.init(stage: .look, reason: .unavailable, draft: nil, feedback: "Private")))
        chat.items.append(.init(kind: .user, text: String(repeating: "y", count: 2800) + "Correction"))
        let style = StyleProfile(palette: " umber ", avoid: ["gloss", "green"])
        let brief = DirectorRequest(transcript: chat, style: style).brief
        #expect(chat.visualBrief.count == 5000)
        #expect(chat.visualBrief.hasPrefix("Premise"))
        #expect(chat.visualBrief.hasSuffix("Correction"))
        #expect(brief == chat.visualBrief + "\nProject palette: umber\nProject exclusions: gloss, green")
    }

    @Test func contradictoryRequestsKeepTheLastMusicDecisionAndFirstUnrelatedSource() {
        let result = BriefPromise.extract(
            userTurns: ["No music. No captions.", "Add music. No captions.", "Remove music."], musicPreference: .score)
        #expect(result.promises.map(\.kind) == [.noCaptions, .silence])
        #expect(result.promises.map(\.source) == ["initial brief", "user feedback #2"])
        #expect(result.negativeResolutions.map(\.meaning) == [.explicitSilence, .remove])
        #expect(result.explicitSilence && !result.expectsMusic)
    }

    @Test func matchingRespectsWordBoundariesAndStableRegisterPriorities() {
        #expect(BriefPromise.classifyRegister("cartography and chartreuse") == .cinematic)
        #expect(BriefPromise.classifyRegister("promo chart") == .dataChart)
        #expect(BriefPromise.classifyRegister("essay promo") == .productPromo)
        #expect(BriefPromise.classifyRegister("conceptual essay") == .essay)
        #expect(BriefPromise.classifyRegister("noir conceptual") == .conceptual)
    }
}
