import Testing

@testable import ArclightCore

@Suite struct ChatChoiceParsingTests {
    @Test func legacySoundTimingAndReplacementFieldsStaySeparate() throws {
        let choice = try ChatChoice.parse(
            id: "item",
            input: [
                "stage": "sound", "question": "  Listen?  ",
                "options": [
                    [
                        "title": "One", "note": "  keep spaces  ",
                        "sound": [
                            "src": "room.wav", "offset": 9, "at": 1.25, "gain": 0.25, "scene": "last",
                            "replace": ["a", "b"],
                        ],
                    ]
                ],
            ])
        let option = try #require(choice.options.first)
        #expect(choice.question == "Listen?")
        #expect(option.id == "A")
        #expect(option.note == "  keep spaces  ")
        #expect(option.sound?.clip.offset == 1.25)
        #expect(option.sound?.clip.gain == 0.25)
        #expect(option.sound?.scene == "last")
        #expect(option.sound?.replace == ["a", "b"])
    }

    @Test func anExplicitMotionTimeOptsOutOfLoopingUnlessRequested() throws {
        let parsed = try ChatChoice.parse(
            id: "c",
            input: [
                "stage": "motion", "question": "Which moment?",
                "options": [
                    ["title": "One", "visual": ["scene": "a"]],
                    ["title": "Two", "visual": ["scene": "b", "time": 0]],
                    ["title": "Three", "visual": ["scene": "c", "times": [1, 2], "loop": true]],
                ],
            ])
        #expect(parsed.options.compactMap { $0.visual?.loop } == [true, false, true])
        #expect(parsed.options.compactMap { $0.visual?.times } == [[0], [0], [1, 2]])
    }

    @Test func duplicateGeneratedAndExplicitIDsFailBeforeTheSecondOptionsPreview() {
        do {
            _ = try ChatChoice.parse(
                id: "choice",
                input: [
                    "stage": "look", "question": "Ready?",
                    "options": [["title": "First"], ["id": "A", "title": "Repeat", "visual": .null]],
                ])
            Issue.record("Duplicate ID accepted")
        } catch {
            #expect(String(describing: error) == "ask_choice: option ids must differ ('A')")
        }
    }

    @Test func savedFrameNotesMustReferToAnExistingStill() {
        var choice = ChatChoice(
            id: "s", stage: .storyboard, question: "Review",
            options: [
                .init(id: "A", title: "Start", visual: .init(scene: "intro", times: [0.25, 1.5]))
            ])
        let valid = ChatChoice.FrameNote(optionID: "A", beat: 1, text: "Later")
        #expect(choice.storyboardFrame(for: valid)?.time == 1.5)
        for beat in [Int.min, -1, 2, Int.max] {
            #expect(choice.storyboardFrame(for: .init(optionID: "A", beat: beat, text: "Missing")) == nil)
        }
        choice.options[0].visual?.loop = true
        #expect(choice.storyboardFrame(for: valid) == nil)
    }
}
