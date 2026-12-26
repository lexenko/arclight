import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension DraftReviewTests {
    @Test func worldStageAndGuideSupportAudiovisualWorldPitches() throws {
        let worldGuide = try #require(Guide.topic("world"))
        #expect(worldGuide.contains("craft a **world**"))
        #expect(worldGuide.contains("World Sprint"))
        #expect(Guide.topic("worlds") == worldGuide)
        #expect(Guide.topic("concept") == worldGuide)
        #expect(Guide.topic("pitch") == worldGuide)
        #expect(ChatChoice.Stage.direction.first == .world)

        // Requires 2–3 distinct worlds with sensory teasers and no body prose.
        #expect(throws: ChatChoiceError.self) {
            try ChatChoice.parse(
                id: "w1",
                input: [
                    "stage": "world", "question": "Which world?",
                    "options": [
                        [
                            "id": "A", "title": "Lonely City",
                            "tags": ["Dark city", "Slow strings"],
                            "note": "Two lit windows answer across a wet skyline.",
                            "visual": ["scene": "world-a", "times": [0.4, 1.8]],
                            "sound": ["src": "world-a-motif.wav"],
                        ]
                    ],
                ])
        }

        let choice = try ChatChoice.parse(
            id: "w2",
            input: [
                "stage": "world", "question": "Which world fits your essay?",
                "options": [
                    [
                        "id": "A", "title": "3am Rain Windows",
                        "tags": ["Dark city", "Slow strings", "Single glow"],
                        "note": "Two lit windows answer across a wet skyline while strings swell and drop.",
                        "visual": ["scene": "world-a", "times": [0.4, 1.6, 2.8]],
                        "sound": ["src": "world-a-motif.wav"],
                    ],
                    [
                        "id": "B", "title": "Empty Observatory",
                        "tags": ["Cold brass", "Ticking dome", "Vast silence"],
                        "note": "A dome opens onto fog while a felt piano motif slows to a halt.",
                        "visual": ["scene": "world-b", "times": [0.5, 2.0]],
                        "sound": ["src": "world-b-motif.wav"],
                    ],
                ],
            ])
        #expect(choice.stage == .world)
        #expect(choice.options[0].tags == ["Dark city", "Slow strings", "Single glow"])
        #expect(choice.options[0].visual?.scene == "world-a")
        #expect(choice.options[0].sound?.clip.src == "world-a-motif.wav")
        let reply = choice.resultText(.init(picked: ["A"], comment: "Keep the strings subtle"))
        #expect(reply.contains("3am Rain Windows"))
        #expect(reply.contains("Slow strings"))
        #expect(reply.contains("world-a"))
        #expect(reply.contains("0.4, 1.6, 2.8"))
        #expect(reply.contains("world-a-motif.wav"))
        #expect(reply.contains("Keep the strings subtle"))
        #expect(reply.contains("stage the decisive action"))
        #expect(!choice.resultText(.init(picked: [], comment: "Try again")).contains("stage the decisive action"))

        var transcript = ChatTranscript()
        transcript.items.append(ChatItem(kind: .user, text: "Make an intro"))
        var answered = choice
        answered.answer = ChatChoice.Answer(picked: ["A"])
        transcript.items.append(ChatItem(kind: .choice, text: "", choice: answered))
        #expect(transcript.visualBrief.contains("World: 3am Rain Windows"))
        #expect(transcript.visualBrief.contains("scene world-a at 0.4, 1.6, 2.8s"))
        #expect(transcript.visualBrief.contains("motif world-a-motif.wav"))
    }

    @Test func worldStageRequiresTwoOrThreeSensoryTeasersWithoutProseBody() throws {
        func option(
            id: String, tags: JSONValue = ["Dark city", "Slow strings", "Single glow"],
            note: JSONValue = "Two lit windows answer across a wet skyline.",
            visual: JSONValue? = ["scene": "world-a", "times": [0.4, 1.6, 2.8]],
            sound: JSONValue? = ["src": "world-a-motif.wav"]
        ) -> JSONValue {
            var dict: [String: JSONValue] = [
                "id": .string(id), "title": .string("World \(id)"), "tags": tags, "note": note,
            ]
            if let visual { dict["visual"] = visual }
            if let sound { dict["sound"] = sound }
            return .object(dict)
        }

        let validTwo: [String: JSONValue] = [
            "stage": "world", "question": "Which world?",
            "options": [option(id: "A"), option(id: "B")],
        ]
        #expect(try ChatChoice.parse(id: "ok2", input: validTwo).options.count == 2)

        let validThree: [String: JSONValue] = [
            "stage": "world", "question": "Which world?",
            "options": [option(id: "A"), option(id: "B"), option(id: "C")],
        ]
        #expect(try ChatChoice.parse(id: "ok3", input: validThree).options.count == 3)

        let invalidCases: [[String: JSONValue]] = [
            // 4 options (> 3)
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A"), option(id: "B"), option(id: "C"), option(id: "D")],
            ],
            // Non-empty body prose
            [
                "stage": "world", "question": "Which?", "body": "Here are three paragraphs explaining each world.",
                "options": [option(id: "A"), option(id: "B")],
            ],
            // Too few tags (1)
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", tags: ["Only one"]), option(id: "B")],
            ],
            // Too many tags (5)
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", tags: ["1", "2", "3", "4", "5"]), option(id: "B")],
            ],
            // Multiline note
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", note: "Line one\nLine two"), option(id: "B")],
            ],
            // Overlong note (> 180 chars)
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", note: .string(String(repeating: "x", count: 181))), option(id: "B")],
            ],
            // Missing visual
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", visual: nil), option(id: "B")],
            ],
            // Loop visual instead of still mood strip
            [
                "stage": "world", "question": "Which?",
                "options": [
                    option(id: "A", visual: ["scene": "world-a", "times": [0.4, 1.6], "loop": true]), option(id: "B"),
                ],
            ],
            // Non-increasing times
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", visual: ["scene": "world-a", "times": [1.6, 0.4]]), option(id: "B")],
            ],
            // More than 3 times
            [
                "stage": "world", "question": "Which?",
                "options": [
                    option(id: "A", visual: ["scene": "world-a", "times": [0.2, 0.8, 1.4, 2.0]]), option(id: "B"),
                ],
            ],
            // Missing sound
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", sound: nil), option(id: "B")],
            ],
            // Sound outside assets/ (absolute path)
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", sound: ["src": "/tmp/evil.wav"]), option(id: "B")],
            ],
            // Sound path traversal
            [
                "stage": "world", "question": "Which?",
                "options": [option(id: "A", sound: ["src": "../outside.wav"]), option(id: "B")],
            ],
        ]
        for invalid in invalidCases {
            #expect(throws: ChatChoiceError.self) {
                try ChatChoice.parse(id: "bad", input: invalid)
            }
        }
    }

    @Test func worldResultAndVisualBriefCarryTeaserSceneAndMotif() throws {
        let choice = try ChatChoice.parse(
            id: "w-ref",
            input: [
                "stage": "world", "question": "Which world should this opening become?",
                "options": [
                    [
                        "id": "A", "title": "Tape Replay",
                        "tags": ["warm near-dark", "slow reveal", "muted strings"],
                        "note": "A macro needle jumps to a knock and key turn before the reels reverse.",
                        "visual": ["scene": "world-tape", "times": [0.3, 1.5, 2.7]],
                        "sound": ["src": "tape-motif.wav"],
                    ],
                    [
                        "id": "B", "title": "Chalk Line",
                        "tags": ["lecture hall", "exact", "solo cello"],
                        "note": "A single chalk line refuses to stay where it was drawn.",
                        "visual": ["scene": "world-chalk", "times": [0.5, 2.1]],
                        "sound": ["src": "chalk-motif.wav"],
                    ],
                ],
            ])
        let result = choice.resultText(.init(picked: ["A"]))
        #expect(result.contains("world-tape"))
        #expect(result.contains("0.3, 1.5, 2.7"))
        #expect(result.contains("tape-motif.wav"))
        #expect(!result.contains("world-chalk"))

        var transcript = ChatTranscript()
        transcript.items.append(ChatItem(kind: .user, text: "Create an existential essay opening"))
        var answered = choice
        answered.answer = ChatChoice.Answer(picked: ["A"])
        transcript.items.append(ChatItem(kind: .choice, text: "", choice: answered))
        let brief = transcript.visualBrief
        #expect(brief.contains("World: Tape Replay"))
        #expect(brief.contains("world-tape"))
        #expect(brief.contains("0.3, 1.5, 2.7"))
        #expect(brief.contains("tape-motif.wav"))
    }
}
