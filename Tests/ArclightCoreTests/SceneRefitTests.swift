import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct SceneRefitTests {
    private func master() throws -> Scene {
        var a = Node(
            id: "a", type: "text",
            props: [
                "text": .value("Title"), "font": .value("$body"), "size": .value(76), "x": .value(50),
                "y": try Prop(json: ["k": [[0, 300], [0.35, 270, "outCubic"]]]),
            ])
        var b = a
        b.id = "b"
        a.end = 1
        b.start = 1
        let art = Node(
            id: "art", type: "group",
            props: [
                "x": .value(1300), "y": .value(350),
                "scale": try Prop(json: ["k": [[0, [1, 2]], [1, [1.5, 2.5], "inOutSine"]]]),
            ])
        let child = Node(
            id: "badge", type: "shape", parent: "art",
            props: [
                "width": .value(80), "height": .value(60), "fill": .value("$accent"),
            ])
        var scene = Scene(id: "master", duration: 2, nodes: [a, b, art, child])
        scene.markers = [Marker(name: "second", t: 1)]
        scene.sounds = [AudioRef(src: "ding.wav")]
        scene.theme = ["accent": "#123456"]
        scene.fps = 24
        return scene
    }

    private var placements: JSONValue {
        [
            [
                "id": "a", "x": 300, "y": 530, "align": "center",
                "fit": [
                    "text": "Learn the whole story today.", "width": 500, "height": 185,
                    "minSize": 42, "maxLines": 2, "shared": "heading",
                ],
            ],
            [
                "id": "b", "x": 300, "y": 530, "align": "center",
                "fit": ["text": "Your turn.", "width": 500, "minSize": 42, "maxLines": 2, "shared": "heading"],
            ],
            ["id": "art", "x": 300, "y": 225, "scaleBy": 0.5],
        ]
    }

    private func refit(_ scene: Scene, _ layers: JSONValue, project: Project = Project(name: "wide")) throws -> Scene {
        try SceneRefit.propose(
            scene: scene, project: project, size: [600, 1000],
            layers: layers.decoded(as: [SceneRefit.Placement].self)
        ).scene
    }

    @Test func sharedFitPreservesExactSourceMotionIdentityAndEditability() throws {
        let scene = try master()
        let next = try refit(scene, placements)
        #expect(next.size == [600, 1000])
        #expect(next.nodes.map(\.id) == scene.nodes.map(\.id))
        #expect(next.nodes[3] == scene.nodes[3])
        #expect(next.nodes[0].end == 1 && next.nodes[1].start == 1)
        #expect(next.duration == 2 && next.fps == 24)
        #expect(next.markers == scene.markers && next.sounds == scene.sounds && next.theme == scene.theme)
        let a = next.nodes[0].props, b = next.nodes[1].props
        #expect(a["text"] == .value("Learn the whole story today."))
        #expect(a["size"] == b["size"])
        let size = try #require(a["size"]?.json.double)
        #expect((42..<76).contains(size))
        #expect(a["y"]?.json == ["k": [[0, 530], [0.35, 500, "outCubic"]]])
        #expect(next.nodes[2].props["scale"]?.json == ["k": [[0, [0.5, 1]], [1, [0.75, 1.25], "inOutSine"]]])
        #expect(try refit(scene, .array(Array(placements.array!.reversed()))) == next)
        let project = Project(name: "test")
        let options: JSONValue = [
            "allLayers": true, "insets": [40, 80, 40, 80], "separate": [["art", "a"], ["b", "art"]],
        ]
        let check = try LayoutAudit(
            scene: next, project: project, options: options.decoded(as: LayoutAudit.Options.self))
        #expect(check.passed)
        #expect(project.size == [1920, 1080])
    }

    @Test func containsEntirePathIncludingIntermediateRotationWithoutRekeyingChildren() throws {
        var scene = try master()
        scene.nodes = Array(scene.nodes.suffix(2))
        scene.nodes[0].props["x"] = try Prop(json: ["k": [[0, 1300], [0.53, 1220, "outCubic"], [1.9, 1340]]])
        scene.nodes[0].props["rotation"] = try Prop(json: ["k": [[0, 0], [0.8, 42], [1.75, 0]]])
        scene.nodes[1].props["x"] = .value(65)
        let adapted = try refit(scene, [["id": "art", "contain": [50, 220, 500, 270]]])
        #expect(adapted.nodes[1] == scene.nodes[1])
        #expect(adapted.nodes[0].props["rotation"] == scene.nodes[0].props["rotation"])
        let x = try #require(adapted.nodes[0].props["x"]?.json["k"]?.array)
        #expect(x.count == 3)
        #expect(x[1].array?.first == 0.53 && x[1].array?.last == "outCubic")
        var options = LayoutAudit.Options()
        options.allLayers = true
        options.insets = [50, 220, 50, 510]
        let scan = try LayoutAudit(scene: adapted, project: Project(name: "test"), options: options)
        let box = try #require(scan.bounds["badge"])
        #expect(scan.passed)
        #expect(near(box.midX, 300, 0.001) && near(box.midY, 355, 0.001))
        #expect(near(box.width, 500, 0.001) || near(box.height, 270, 0.001))
        for invalid: JSONValue in [
            [["id": "art", "contain": [100, 100, 501, 250]]],
            [["id": "art", "contain": [10, 10, 500, 250], "x": 50]],
            [["id": "badge", "contain": [10, 10, 500, 250]]],
        ] {
            #expect(throws: (any Error).self) { try refit(scene, invalid) }
        }
    }

    @Test func wrapsWithoutSplittingWordsShrinkingPastFloorOrRewritingInput() throws {
        let scene = try master()
        let hard: JSONValue = [
            ["id": "a", "fit": ["text": "Save\nas PDF", "width": 400, "maxLines": 2, "minSize": 36]]
        ]
        #expect(try refit(scene, hard).node("a")?.props["text"] == .value("Save\nas PDF"))
        for bad: JSONValue in [
            [["id": "a", "fit": ["text": "CatalogNumber", "width": 100, "minSize": 38, "maxLines": 10]]],
            [["id": "a", "fit": ["text": "Too tall", "width": 500, "height": 8, "minSize": 36, "maxLines": 1]]],
            [["id": "a", "fit": ["width": 500, "minSize": 100, "maxLines": 2]]],
            [["id": "a", "fit": ["width": 500, "minSize": 36, "text": "{v}", "maxLines": 1]]],
            [
                ["id": "a", "fit": ["width": 300, "minSize": 36, "maxSize": 48, "shared": "x", "maxLines": 1]],
                ["id": "b", "fit": ["width": 300, "minSize": 50, "shared": "x", "maxLines": 1]],
            ],
            [["id": "a", "x": 400], ["id": "a", "y": 50]], [["id": "missing", "x": 60]], [["id": "art", "scaleBy": 0]],
        ] {
            #expect(throws: (any Error).self) { try refit(scene, bad) }
        }
    }

    @Test func protectsDynamicLocalizedAndRichTypeAndNonNumericMotion() throws {
        var scene = try master()
        let font = scene.nodes[0].props["font"]
        var project = Project(name: "test")
        project.language = "en"
        var variant = LanguageVariant()
        variant.text["Title"] = "First name"
        project.languages = ["en": variant]
        #expect(throws: (any Error).self) { try refit(scene, placements, project: project) }
        scene.nodes[0].props["font"] = .value("NotAnInstalledFace-999")
        #expect(throws: (any Error).self) { try refit(scene, placements) }
        scene.nodes[0].props["font"] = font
        for (prop, value): (String, Prop) in [
            ("x", .expr("t*30")), ("y", .value("$height")), ("size", .expr("t+50")),
            ("runs", .value([["text": "rich"]])), ("text", .value("€{v}")),
        ] {
            var source = scene
            source.nodes[0].props[prop] = value
            #expect(throws: (any Error).self) { try refit(source, placements) }
        }
    }

    @Test(.requiresMetal) func mcpDryRunsRejectsUnsafeOrStaleAndSavesOneRevision() throws {
        var scene = try master()
        scene.sounds = nil
        let temp = try TempProject("refit", scenes: [scene])
        defer { temp.remove() }
        let server = MCPServer(projectPath: temp.url.path, chat: true)
        let tool = try #require(server.tools.first { $0.name == "scene_refit" })
        let check = try #require(server.tools.first { $0.name == "layout_check" })
        #expect(!tool.readOnly && check.readOnly)
        func reopen() throws -> Scene { try ProjectStore(url: temp.url).scene("master") }
        let original = try reopen()
        let args: [String: JSONValue] = [
            "scene": "master", "rev": .number(Double(original.rev)), "layers": placements,
            "size": [600, 1000], "insets": [40, 80, 40, 80],
        ]
        let dry = try tool.run(args.merging(["dryRun": true]) { _, v in v })
        #expect(dry.first?["text"]?.string?.contains("Layout clear") == true)
        for changes: [String: JSONValue] in [
            ["size": [300, 1000]], ["rev": -1], ["inset": [1, 2, 3, 4]], ["dryRun": "false"],
            ["layers": [["id": "a", "scale": 2]]], ["layers": [["id": "a", "fit": ["minsize": 50]]]],
        ] {
            let bad = args.merging(changes) { _, v in v }
            #expect(throws: (any Error).self) { try tool.run(bad) }
        }
        #expect(try reopen() == original)
        _ = try tool.run(args)
        let saved = try reopen()
        #expect(saved.rev == original.rev + 1)
        #expect(saved.size == [600, 1000])
        #expect(try ProjectStore(url: temp.url).project.size == [1920, 1080])
        #expect(throws: (any Error).self) { try tool.run(args) }
        #expect(try reopen() == saved)
    }
}
