import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct DraftSceneTests {
    private func run(_ s: MCPServer, _ name: String, _ args: [String: JSONValue]) throws -> String {
        guard let tool = s.tools.first(where: { $0.name == name }) else { throw ToolError("no tool \(name)") }
        return try tool.run(args).compactMap { $0.object?["text"]?.string }.joined(separator: "\n")
    }

    @Test func draftsStayOutOfTheWayAndCarryTheirOwnTokens() throws {
        let tp = try TempProject("drafts")
        let server = MCPServer(projectPath: tp.url.path)
        _ = try run(server, "scene_create", ["id": "main", "nodes": [["id": "t", "type": "text", "text": "Hi"]]])
        _ = try run(
            server, "scene_create",
            [
                "id": "look-a", "draft": true, "duration": 1, "theme": ["accent": "#00E5FF"],
                "nodes": [["id": "t", "type": "text", "text": "Hi", "color": "$accent"]],
            ])
        let store = try ProjectStore(url: tp.url)
        #expect(store.orderedScenes.map(\.id) == ["main"])
        #expect(store.draftScenes.map(\.id) == ["look-a"])
        let look = try store.scene("look-a")
        #expect(look.isDraft)
        #expect(look.theme(over: ["accent": "#FF0000", "bg": "#000"]) == ["accent": "#00E5FF", "bg": "#000"])
        #expect(try run(server, "project_get", [:]).contains("drafts (direction stages"))

        _ = try run(server, "scene_create", ["id": "intro", "copy_from": "look-a"])
        let intro = try ProjectStore(url: tp.url).scene("intro")
        #expect(!intro.isDraft && intro.theme == nil && intro.nodes.count == 1)

        server.authorization.approve = { $0.capability == .delete }
        #expect(try run(server, "scene_delete", ["drafts": true]) == "deleted drafts: look-a")
        let after = try ProjectStore(url: tp.url)
        #expect(after.draftScenes.isEmpty && after.orderedScenes.map(\.id) == ["main", "intro"])
    }

    @Test func directionCardsRejectBrokenPreviewsWithoutBlockingOtherDrafts() throws {
        let tp = try TempProject("preview-check")
        defer { tp.remove() }
        let server = MCPServer(projectPath: tp.url.path, chat: true)
        for id in ["good", "broken"] {
            let node: JSONValue =
                id == "good"
                ? ["id": "title", "type": "text", "text": "Hello"]
                : ["id": "mark", "type": "symbol", "symbol": "missing/not-there"]
            _ = try run(server, "scene_create", ["id": .string(id), "duration": 1, "draft": true, "nodes": [node]])
        }
        func ask(_ scene: String, _ times: JSONValue) throws -> String {
            try run(
                server, "ask_choice",
                [
                    "stage": "look", "question": "Keep this?",
                    "options": [["id": "a", "title": "A", "visual": ["scene": .string(scene), "times": times]]],
                ])
        }
        #expect(try run(server, "project_check", [:]) == "no problems")
        #expect(try run(server, "project_check", ["drafts": true]).contains("missing/not-there"))
        #expect(throws: (any Error).self) { try ask("missing", [0.5]) }
        #expect(throws: (any Error).self) { try ask("broken", [0.5]) }
        for times: JSONValue in [[], [-0.1], [0, "bad"], [2]] {
            #expect(throws: (any Error).self) { try ask("good", times) }
        }
        #expect(throws: ToolError.self) { try ask("good", [0.5]) }
        _ = try run(server, "render_frames", ["shots": [["scene": "good", "times": [0.5]]]])
        #expect(throws: ToolError.self) { try ask("good", [0, 0.5, 1]) }
        _ = try run(server, "render_frames", ["scene": "good", "times": [0, 1]])
        #expect(try ask("good", [0, 0.5, 1]).contains("Submitted"))
        _ = try run(
            server, "scene_apply", ["scene": "good", "ops": [["op": "set", "id": "title", "text": "Updated"]]])
        #expect(throws: ToolError.self) { try ask("good", [0.5]) }
        _ = try run(server, "render_frames", ["scene": "good", "times": [0.5]])
        #expect(try ask("good", [0.5]).contains("Submitted"))
        _ = try run(server, "history", ["scene": "good", "revert_to": 1])
        #expect(throws: ToolError.self) { try ask("good", [0.5]) }
        _ = try run(server, "render_frames", ["scene": "good", "times": [0.5]])
        #expect(try ask("good", [0.5]).contains("Submitted"))

        var timed = Scene(id: "timed", duration: 2)
        timed.draft = true
        timed.theme = ["logo": "missing/not-there"]
        var mark = Node(id: "mark", type: "symbol", props: ["symbol": .value("$logo")])
        mark.start = 1
        timed.nodes = [
            Node(id: "title", type: "text", props: ["text": .value("Hi")]),
            Node(id: "alternate", type: "image", props: ["src": .value("missing.png"), "visible": .value(false)]),
            mark,
        ]
        let store = try ProjectStore(url: tp.url)
        try store.save(scene: timed)
        _ = try run(server, "render_frames", ["scene": "timed", "times": [0.5]])
        #expect(try ask("timed", [0.5]).contains("Submitted"))
        #expect(throws: (any Error).self) { try ask("timed", [0.5, 1.5]) }
        #expect(try run(server, "project_check", ["drafts": true]).contains("timed/mark"))
    }

    @Test func previewChecksOnlyActiveRepeaterArtworkAndModels() throws {
        let tp = try TempProject("preview-variants")
        defer { tp.remove() }
        var scene = Scene(id: "look", duration: 2)
        let expr = ExprEngine()
        func issues(_ times: [Double]) -> [Problem] {
            Doctor.previewProblems(scene, times: times, in: tp.store, expr: expr)
        }
        scene.nodes = [
            Node(
                id: "row", type: "repeater",
                props: [
                    "cols": .value(2), "rows": .value(1),
                    "items": .value([["symbol": "basic/dot"], ["src": "absent.png"]]),
                    "instance": .value(["variant": ["expr": "t < 1 ? 0 : 1"]]),
                ])
        ]
        #expect(issues([0.5]).isEmpty)
        #expect(issues([0.5, 1.5]).first?.message.contains("items[1]") == true)
        scene.nodes[0].props["instance"] = .value(["variant": 1, "opacity": 0])
        #expect(issues([1.5]).isEmpty)
        scene.nodes = [Node(id: "model", type: "model", props: ["src": .value("missing.glb")])]
        #expect(issues([0.5]).first?.message.contains("model 'missing.glb'") == true)
        scene.nodes[0].props["opacity"] = .value(0.00001)
        #expect(issues([0.5]).isEmpty)
        scene.nodes = [Node(id: "empty", type: "model")]
        #expect(issues([0.5]).first?.message.contains("src") == true)
        scene.nodes = [Node(id: "empty", type: "image", props: ["src": .value("")])]
        #expect(issues([0.5]).first?.message.contains("src") == true)
    }

    @Test func effectHelpUsesThePropertiesAcceptedByTheRenderer() throws {
        let effects = try #require(Guide.topic("effects,edit"))
        #expect(effects.contains("effects.dropShadow") && effects.contains("effects.glow"))
        #expect(effects.contains("scene_apply"))
        let ramp = try #require(Guide.topic("duotone"))
        #expect(ramp.contains("shadows") && ramp.contains("highlights"))
        #expect(Guide.topic("mask")?.contains("invert") == true)
        #expect(Guide.topic("glow") == Guide.topic("effects.glow"))
        #expect(Guide.topic("text,project")?.contains("project_update") == true)
        #expect(Guide.topic("effects.invalid") == nil)
    }

    @Test func artworkHelpDistinguishesLayerPathsFromRepeaterItems() throws {
        let guide = try #require(Guide.topic("symbols,group,effects,path,repeat"))
        #expect(guide.contains("Inline paths belong in repeater items"))
        #expect(guide.contains("symbol_save"))
        #expect(guide.contains("# repeater"))
        #expect(guide == Guide.topic("symbols,group,effects,repeater"))
        let artwork = try #require(Guide.topic("symbol,effects,grain"))
        #expect(artwork.contains("grain") && !artwork.contains("effects.grain"))
    }

    @Test func guideHasTheDirectionTopic() {
        #expect(Guide.topic("direction")?.contains("ask_choice") == true)
        #expect(Guide.topic("storyboard") == Guide.topic("direction"))
        #expect(Guide.topicNames.contains("direction"))
    }

    @Test func lookExplorationKeepsDecisionsInDrafts() throws {
        let look = try #require(Guide.topic("look"))
        #expect(look == Guide.topic("direction"))
        #expect(look.contains("draft:true"))
        #expect(look.contains("scene-local theme"))
        #expect(!look.contains("10 layers"))
        #expect(!look.contains("one render call per draft"))
        for instructions in ["", ChatPrompt.workflowSummary, Guide.instructions] {
            let prompt = ChatPrompt.system(instructions: instructions, projectPath: "/tmp/example.arclight")
            #expect(prompt.contains("Keep experiments local to drafts"))
            #expect(!prompt.contains("use style_set before generating art"))
            #expect(prompt.contains("focus or region"))
        }
    }

    @Test func quickstartListsTheSupportedShapeKinds() throws {
        let field = try #require(Schema.node("shape")?.fields.first { $0.name == "shape" })
        guard case .choice(let kinds) = field.kind else {
            Issue.record("Expected shape to be an enumerated field")
            return
        }
        let line = try #require(Guide.quickstart.split(separator: "\n").first { $0.hasPrefix("shape:") })
        for kind in kinds { #expect(line.contains("\"\(kind)\"")) }
    }
}
