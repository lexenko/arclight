import CoreGraphics
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct DraftReviewTests {
    @Test func artDirectionIsAvailableInChatAndGuide() throws {
        let system = ChatPrompt.system(instructions: Guide.instructions, projectPath: "test")
        #expect(system.contains(ArtDirection.standard))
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
            #expect(prompt.contains(study.technique))
            #expect(prompt.contains(study.alternative))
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
            #expect(!prompt.contains(study.payoff))
            #expect(!ArtDirection.opening(for: id).contains(study.story))
            stories[study.technique, default: []].insert(study.story)
        }
        #expect(stories.values.contains { $0.count > 1 })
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
        let response = try ask("quickstart,storyboard", pitch)
        #expect(response.hasSuffix(Guide.developTreatment))
        #expect(!response.contains(pitch))
        #expect(try ask("art_direction", pitch).hasSuffix(Guide.developTreatment))
        let create = try #require(server.tools.first { $0.name == "scene_create" })
        _ = try create.run([
            "id": "look", "draft": true, "duration": 1,
            "nodes": [["id": "title", "type": "text", "text": "Film"]],
        ])
        #expect(try ask("direction", pitch) == Guide.direction)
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
        #expect(try call("ask_choice", ask).contains("Shown"))
        try call("scene_apply", ["scene": "strip", "ops": [["op": "set", "id": "title", "text": "Change"]]])
        try call("render_frames", ["scene": "strip", "times": [2.5]])
        #expect(throws: ToolError.self) { try call("ask_choice", ask) }
        let full = try call("render_frames", ["scene": "strip", "times": [0.5, 1.5, 2.5]])
        #expect(full.contains("100%"))
        #expect(try call("ask_choice", ask).contains("Shown"))
    }

    @Test func compositionHintIsAdvisoryAndRequiresRepeatedPixels() throws {
        func solid(_ brightness: CGFloat) throws -> CGImage {
            let context = try #require(ImageData.context(96, 54))
            context.setFillColor(CGColor(gray: brightness, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 96, height: 54))
            return try #require(context.makeImage())
        }
        let black = try solid(0), white = try solid(1)
        #expect(DraftReview.compositionHint([black, black]) == nil)
        #expect(DraftReview.compositionHint([black, white, black]) == nil)
        #expect(DraftReview.compositionHint([white, white, white]) != nil)
        #expect(DraftReview.compositionHint([white, white, black, black, black]) != nil)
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
}
