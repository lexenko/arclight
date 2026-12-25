import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct DraftReviewTests {
    @Test func artDirectionIsAvailableInChatAndGuide() throws {
        let system = ChatPrompt.system(instructions: Guide.instructions, projectPath: "test")
        #expect(system.contains(ArtDirection.standard))
        #expect(system.hasPrefix(ChatPrompt.constitution))
        #expect(!system.contains(ArtDirection.artwork))
        #expect(!system.contains(ArtDirection.motion))
        #expect(ArtDirection.guide.contains(ArtDirection.motion))
        #expect(ArtDirection.guide.contains(ArtDirection.artwork))
        #expect(ArtDirection.guide.contains(ArtDirection.sourceCheck))
        #expect(!system.contains("guide(\"patterns\")"))
        #expect(Guide.topic("patterns") != nil)
        #expect(Guide.topic("art_direction") == ArtDirection.guide)
        let direction = try #require(Guide.topic("direction"))
        #expect(direction.contains(ArtDirection.guide))
        #expect(Guide.topic("art_direction,storyboard") == direction)
    }

    @Test func explorationIsStableAndClearsWhenArtworkAppears() {
        func context(_ seed: String?) -> TurnContext {
            TurnContext(
                editorNote: nil, projectNotes: nil, style: nil, sound: nil, direction: "direct",
                creativeDirection: seed.map { ArtDirection.opening(for: $0) })
        }
        let initial = context("film-1")
        #expect(initial != context("film-2"))
        #expect(context("film-1").prompt(after: initial).isEmpty)
        #expect(context(nil).prompt(after: initial).contains("<creative_direction>Cleared."))
    }

    @Test func anOpeningCanLeadToDifferentContrastingLooks() {
        var partners: [String: Set<String>] = [:]
        for index in 0..<128 {
            let id = "study-\(index)"
            let study = ArtDirection.study(for: id)
            let prompt = ArtDirection.opening(for: id)
            #expect(study.technique != study.alternative)
            #expect(study.action != study.otherAction)
            #expect(prompt.contains(study.action))
            #expect(prompt.contains(study.otherAction))
            #expect(prompt.contains(study.technique))
            #expect(prompt.contains(study.alternative))
            #expect(prompt.contains(study.light))
            #expect(study.colour != study.otherColour)
            #expect(prompt.contains(study.colour))
            #expect(prompt.contains(study.otherColour))
            partners[study.technique, default: []].insert(study.alternative)
        }
        #expect(partners.count > 1)
        #expect(partners.values.contains { $0.count > 1 })
    }

    @Test func sequencesCanTellDifferentStoriesInTheSameMedium() {
        var stories: [String: Set<String>] = [:]
        for index in 0..<128 {
            let id = "study-\(index)-direct"
            let study = ArtDirection.study(for: id)
            let prompt = ArtDirection.opening(for: id, exploreLooks: false)
            #expect(prompt.contains(study.story))
            #expect(prompt.contains(study.technique))
            #expect(!prompt.contains(study.alternative))
            #expect(!prompt.contains(study.light))
            #expect(prompt.contains(study.colour))
            #expect(!prompt.contains(study.otherColour))
            #expect(!ArtDirection.opening(for: id).contains(study.story))
            stories[study.technique, default: []].insert(study.story)
        }
        #expect(stories.values.contains { $0.count > 1 })
    }

    @Test func contactWindowUsesNativeFramesAndClampsAtBoundaries() throws {
        #expect(try MCPServer.contactTimes(duration: 1, fps: 25) == [0, 0.32, 0.64, 0.96])
        #expect(try MCPServer.contactTimes(duration: 0.09, fps: 25) == [0, 0.04, 0.08])
        #expect(throws: ToolError.self) { try MCPServer.contactTimes(duration: .infinity, fps: 30) }
        let fps = 24000.0 / 1001
        let center = try MCPServer.contactTimes(around: 0.501, duration: 1, fps: fps)
        #expect(center == (10...14).map { Double($0) / fps })
        #expect(try MCPServer.contactTimes(around: 0, duration: 1, fps: 25) == [0, 0.04, 0.08])
        #expect(try MCPServer.contactTimes(around: 1, duration: 1, fps: 25) == [0.88, 0.92, 0.96])
        #expect(try MCPServer.contactTimes(around: 0, duration: 0.01, fps: 25) == [0])
        for seconds in [-0.1, 1.1, Double.nan, .infinity] {
            #expect(throws: ToolError.self) { try MCPServer.contactTimes(around: seconds, duration: 1, fps: fps) }
        }
        #expect(throws: ToolError.self) { try MCPServer.contactTimes(around: 0, duration: 1, fps: 0) }
    }

    @Test func movingDraftStudiesRespectScopeAndActualSamples() throws {
        let project = try TempProject("contact-window")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        let render = try #require(server.tools.first { $0.name == "render_frames" })
        for id in ["work", "real"] {
            _ = try create.run([
                "id": .string(id), "draft": .bool(id == "work"), "duration": 2,
                "nodes": [["id": "title", "type": "text", "text": "Film", "x": 160, "y": 160]],
            ])
        }
        func images(_ args: [String: JSONValue]) throws -> Int {
            let result = try render.run(args)
            let count = result.filter { $0["type"] == "image" }.count
            let caption = result.compactMap { $0["text"]?.string }.joined()
            #expect(caption.contains("grayscale") == (count == 2))
            return count
        }
        #expect(try images(["scene": "work", "around": 1]) == 2)
        #expect(try images(["scene": "work", "around": 1, "values": false]) == 1)
        #expect(try images(["scene": "real", "around": 1]) == 1)
        #expect(try images(["scene": "real", "time": 0.5, "values": true]) == 2)
        #expect(try images(["shots": [["scene": "work", "times": [0, 0.5, 1]]]]) == 2)
        #expect(
            try images(["shots": [["scene": "work", "times": [0, 0.5, 1]], ["scene": "real", "times": [0.5]]]]) == 1)
        for key in ["time", "times", "region", "focus", "shots"] {
            #expect(throws: ToolError.self) { try render.run(["scene": "work", "around": 1, key: 0]) }
        }
        #expect(throws: ToolError.self) { try render.run(["scene": "work", "around": "later"]) }
        #expect(throws: ToolError.self) { try render.run(["scene": "work", "values": true, "focus": "title"]) }
    }

    @Test func compareSingleFramesAcrossDraftsOnly() throws {
        let project = try TempProject("compare-looks")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        let render = try #require(server.tools.first { $0.name == "render_frames" })
        for id in ["one", "two", "real"] {
            _ = try create.run([
                "id": .string(id), "draft": .bool(id != "real"), "duration": 2,
                "nodes": [["id": "title", "type": "text", "text": "Frame", "x": 120, "y": 100]],
            ])
        }
        func inspect(_ second: String, times: JSONValue = [0.5]) throws -> String {
            try render.run([
                "shots": [["scene": "one", "times": [0.5]], ["scene": .string(second), "times": times]]
            ]).compactMap { $0["text"]?.string }.joined()
        }
        #expect(try inspect("two").contains(ArtDirection.comparisonReview))
        #expect(try inspect("real").contains(ArtDirection.stillReview))
        #expect(try inspect("two", times: [0.5, 1.5]).contains(ArtDirection.sequenceReview))
        let ask = try #require(server.tools.first { $0.name == "ask_choice" })
        _ = try ask.run([
            "stage": "look", "question": "Which?",
            "options": [
                ["title": "Current", "visual": ["scene": "real", "time": 0.5]],
                ["title": "Proposed", "visual": ["scene": "one", "time": 0.5]],
            ],
        ])
    }

    @Test func smallStudiesKeepFramingAndLeaveTheImageUnlabelled() throws {
        let context = try #require(ImageData.context(240, 480))
        context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 240, height: 480))
        let image = try #require(context.makeImage())
        let proof = try ImageData.decode(DraftImages.valueStudy([image]))
        #expect(proof.width == 90)
        #expect(proof.height == 180)
        let pixels = try #require(ImageData.context(proof.width, proof.height))
        pixels.draw(proof, in: CGRect(x: 0, y: 0, width: proof.width, height: proof.height))
        let data = try #require(pixels.data?.assumingMemoryBound(to: UInt8.self))
        defer { withExtendedLifetime(pixels) {} }
        let mid = Int(data[90 * pixels.bytesPerRow + 45 * 4])
        #expect((1...254).contains(mid))
        for y in [0, 90, 179] {
            for x in [0, 45, 89] {
                let i = y * pixels.bytesPerRow + x * 4
                #expect((0...2).allSatisfy { abs(Int(data[i + $0]) - mid) <= 2 })
            }
        }
    }

    @Test func lookComparisonUsesOneCurrentSheetAndASeparateSmallProof() throws {
        let p = try TempProject("look-proof")
        defer { p.remove() }
        let server = MCPServer(projectPath: p.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> [JSONValue] {
            try #require(server.tools.first { $0.name == name }).run(args)
        }
        for id in ["one", "two", "three"] {
            try call(
                "scene_create",
                [
                    "id": .string(id), "draft": true, "duration": 2,
                    "nodes": [["id": "title", "type": "text", "text": "Film", "x": 160, "y": 160]],
                ])
            let single = try call("render_frames", ["scene": .string(id), "times": [0.5]])
            #expect(single.filter { $0["type"] == "image" }.count == 1)
        }
        let card: [String: JSONValue] = [
            "stage": "look", "question": "Which?",
            "options": [
                ["title": "One", "visual": ["scene": "one", "time": 0.5]],
                ["title": "Two", "visual": ["scene": "two", "time": 0.5]],
                ["title": "Three", "visual": ["scene": "three", "time": 0.5]],
            ],
        ]
        let a: JSONValue = ["scene": "one", "times": [0.5]]
        let b: JSONValue = ["scene": "two", "times": [0.5]]
        let c: JSONValue = ["scene": "three", "times": [0.5]]
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        for pair in [[a, b], [a, c], [b, c]] {
            try call("render_frames", ["shots": .array(pair)])
        }
        try call("render_frames", ["shots": [a, b, ["scene": "three", "times": [0.7]]]])
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        let result = try call("render_frames", ["shots": [c, b, a]])
        let images = result.compactMap { $0["data"]?.string }
        #expect(images.count == 2)
        let data = try #require(images.last.flatMap { Data(base64Encoded: $0) })
        let proof = try ImageData.decode(data)
        #expect(proof.width == 364)
        #expect(proof.height <= 364)
        try call("render_frames", ["scene": "one", "times": [0.5]])
        try call("ask_choice", card)
        try call("scene_apply", ["scene": "two", "ops": [["op": "set", "id": "title", "text": "Edit"]]])
        try call("render_frames", ["scene": "two", "times": [0.5]])
        #expect(throws: ToolError.self) { try call("ask_choice", card) }
        try call("render_frames", ["shots": [a, b, c]])
        try call("ask_choice", card)
    }

    @Test func treatmentIsOnlyChallengedOnAnOpenBrief() throws {
        let project = try TempProject("pitch")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let guide = try #require(server.tools.first { $0.name == "guide" })
        func ask(_ topic: String, _ pitch: String = "") throws -> String {
            try guide.run(["topic": .string(topic), "treatment": .string(pitch)])
                .compactMap { $0["text"]?.string }.joined()
        }
        #expect(try ask("direction") == Guide.direction)
        #expect(try ask("direction", "   ") == Guide.direction)
        #expect(try ask("symbols", "Something") == Guide.topic("symbols"))
        let pitch = "A tired porter walks through an empty station."
        let challenge = Guide.challengePremise(pitch)
        #expect(challenge.contains("test one alternative"))
        #expect(!challenge.contains(pitch))
        #expect(try ask("world", pitch) == Guide.world + "\n\n" + challenge)
        #expect(try ask("worlds,quickstart", pitch).hasSuffix(challenge))
        #expect(try ask("world") == Guide.world)
        #expect(Set((0..<64).map { Guide.challengePremise("Idea \($0)") }).count >= 4)
        let response = try ask("quickstart,storyboard", pitch)
        #expect(response.hasSuffix(Guide.developTreatment(pitch)))
        #expect(!response.contains(pitch))
        #expect(try ask("quickstart,storyboard", "  " + pitch + "\n") == response)
        let variants = Set((0..<64).map { Guide.developTreatment("Shot \($0)") })
        #expect(variants.count >= 4)
        #expect(!Guide.developTreatment("{{countershot}}").contains("{{"))
        #expect(try ask("art_direction", pitch).hasSuffix(Guide.developTreatment(pitch)))
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        _ = try create.run([
            "id": "look", "draft": true, "duration": 1,
            "nodes": [["id": "title", "type": "text", "text": "Film"]],
        ])
        #expect(try ask("direction", pitch) == Guide.direction)
        #expect(try ask("world", pitch) == Guide.world)
    }

    @Test func reviewRequiresEveryFullFrameOfTheCurrentRevision() throws {
        let p = try TempProject("art-direction")
        defer { p.remove() }
        let server = MCPServer(projectPath: p.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            return try tool.run(args).compactMap { $0["text"]?.string }.joined(separator: "\n")
        }
        try call(
            "scene_create",
            [
                "id": "strip", "draft": true, "duration": 3,
                "nodes": [["id": "title", "type": "text", "text": "Still", "x": 160, "y": 160]],
            ])
        let ask: [String: JSONValue] = [
            "stage": "storyboard", "question": "Does this flow?",
            "options": [["id": "A", "title": "A", "visual": ["scene": "strip", "times": [0.5, 1.5, 2.5]]]],
        ]
        let partial = try call("render_frames", ["scene": "strip", "times": [0.5, 1.5]])
        #expect(partial.contains(ArtDirection.sequenceReview))
        try call("render_frames", ["scene": "strip", "time": 2.5, "focus": "title"])
        #expect(throws: ToolError.self) { try call("ask_choice", ask) }
        let last = try call("render_frames", ["shots": [["scene": "strip", "times": [2.5]]]])
        #expect(last.contains(ArtDirection.stillReview))
        #expect(throws: ToolError.self) { try call("ask_choice", ask) }
        try call("render_frames", ["scene": "strip", "times": [2.5, 1.5, 0.5]])
        #expect(throws: ToolError.self) { try call("ask_choice", ask) }
        try call("render_frames", ["shots": [["scene": "strip", "times": [0, 0.5, 1.5, 2.5]]]])
        #expect(try call("ask_choice", ask).contains("Submitted"))
        try call("scene_apply", ["scene": "strip", "ops": [["op": "set", "id": "title", "text": "Change"]]])
        try call("render_frames", ["scene": "strip", "times": [2.5]])
        #expect(throws: ToolError.self) { try call("ask_choice", ask) }
        let full = try call("render_frames", ["scene": "strip", "times": [0.5, 1.5, 2.5]])
        #expect(full.contains("100%"))
        #expect(try call("ask_choice", ask).contains("Submitted"))
    }

    @Test func compositionHintIsAdvisoryAndRequiresRepeatedPixels() throws {
        func solid(_ brightness: CGFloat) throws -> CGImage {
            let context = try #require(ImageData.context(96, 54))
            context.setFillColor(CGColor(gray: brightness, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 96, height: 54))
            return try #require(context.makeImage())
        }
        let black = try solid(0), white = try solid(1)
        #expect(DraftImages.compositionHint([black, black]) == nil)
        #expect(DraftImages.compositionHint([black, white, black]) == nil)
        #expect(DraftImages.compositionHint([white, white, white]) != nil)
        #expect(DraftImages.compositionHint([white, white, black, black, black]) != nil)
    }

    @Test func loopSamplingPreservesPlaybackTime() {
        for duration in [0.5, 2.2, 5.0, 9.0] {
            let times = ChatChoice.Visual.loopTimes(duration: duration)
            #expect(times.count <= 40)
            for (index, time) in times.enumerated() {
                let t = time + duration / Double(times.count) / 2
                #expect(ChatChoice.Visual.loopIndex(elapsed: t, duration: duration, count: times.count) == index)
                #expect(
                    ChatChoice.Visual.loopIndex(elapsed: duration + t, duration: duration, count: times.count) == index)
            }
            #expect(ChatChoice.Visual.loopIndex(elapsed: duration, duration: duration, count: times.count) == 0)
        }
    }

    @Test func movingLooksRequireOneOrderedSheetAndReachTheIndependentReviewer() throws {
        let project = try TempProject("loop-review")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            return try tool.run(args).compactMap { $0["text"]?.string }.joined()
        }
        try call(
            "scene_create",
            [
                "id": "tilt", "draft": true, "duration": 2,
                "nodes": [["type": "text", "id": "word", "text": "Turn", "x": 200, "y": 200]],
            ])
        func card(_ times: JSONValue) -> [String: JSONValue] {
            [
                "stage": "look", "question": "How does it feel?",
                "options": [["id": "a", "title": "A", "visual": ["scene": "tilt", "loop": true, "times": times]]],
            ]
        }
        for samples: JSONValue in [[0], [0, 1], [0, 1, 1], [1, 0, 1.5], [0, 1, 3]] {
            #expect(throws: ToolError.self) { try call("ask_choice", card(samples)) }
        }
        let input = card([0, 0.6, 1.7])
        try call("render_frames", ["scene": "tilt", "times": [0, 0.6]])
        try call("render_frames", ["scene": "tilt", "time": 1.7])
        #expect(throws: ToolError.self) { try call("ask_choice", input) }
        try call("render_frames", ["scene": "tilt", "times": [1.7, 0.6, 0]])
        #expect(throws: ToolError.self) { try call("ask_choice", input) }
        try call("render_frames", ["scene": "tilt", "times": [0, 0.6, 1.7]])
        #expect(try call("ask_choice", input).contains("Submitted"))
        let choice = try ChatChoice.parse(id: "x", input: input)
        #expect(choice.resultText(.init(picked: ["a"])).contains("1.7"))
        let blind = try #require(VisualReview(choice, brief: "secret"))
        #expect(blind.frames.map(\.time) == [0, 0.6, 1.7])
        #expect(!blind.readingPrompt.contains("secret"))
        #expect(blind.readingPrompt.contains("What changed"))
        #expect(VisualReview(choice, brief: "Action")?.frames.count == 3)
        try call("scene_apply", ["scene": "tilt", "ops": [["op": "set", "id": "word", "text": "New"]]])
        #expect(throws: ToolError.self) { try call("ask_choice", input) }
    }

    @Test func motionPreviewsRemainIndependentFromLookReview() throws {
        let loop: JSONValue = ["title": "Test", "visual": ["scene": "draft", "loop": true]]
        let motion = try ChatChoice.parse(
            id: "m", input: ["stage": "motion", "question": "Timing?", "options": [loop]])
        #expect(motion.options.first?.visual?.loop == true)
        #expect(VisualReview(motion, brief: "") == nil)
        let moving: JSONValue = ["title": "A", "visual": ["scene": "draft", "loop": true, "times": [0, 1, 2]]]
        for options: JSONValue in [[loop], [moving, ["title": "Missing"]], [moving, moving, moving, moving, moving]] {
            #expect(throws: ChatChoiceError.self) {
                try ChatChoice.parse(id: "l", input: ["stage": "look", "question": "Which?", "options": options])
            }
        }
    }

    @Test func storyboardCannotSilentlyOmitFrames() {
        for options: JSONValue in [
            [], [["title": "Text"]],
            [["title": "Loop", "visual": ["scene": "draft", "loop": true]]],
            [["title": "Long", "visual": ["scene": "draft", "times": [0, 1, 2, 3, 4, 5, 6, 7, 8]]]],
        ] {
            #expect(throws: ChatChoiceError.self) {
                try ChatChoice.parse(
                    id: "test", input: ["stage": "storyboard", "question": "Ready?", "options": options])
            }
        }
    }

    @Test func lookSelectionNamesOnlyTheActualReference() {
        let choice = ChatChoice(
            id: "choice", stage: .look, question: "Which?",
            options: [
                .init(id: "A", title: "Line", visual: .init(scene: "ink", times: [1.25])),
                .init(id: "B", title: "Wash", visual: .init(scene: "water", times: [0.5])),
            ])
        let reply = choice.resultText(.init(picked: ["A"]))
        #expect(reply.contains("scene ink, t=1.25s"))
        #expect(!reply.contains("water"))
        #expect(!choice.resultText(.init(comment: "Start over")).contains("scene ink"))
    }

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
