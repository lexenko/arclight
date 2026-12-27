import Foundation
import Testing

@testable import ArclightCore

@Suite struct LayoutAuditTests {
    private let project = Project(name: "sample", size: [600, 400], fps: 12)

    private func check(
        _ scene: Scene, _ options: JSONValue = [:], project override: Project? = nil
    ) throws -> LayoutAudit {
        try LayoutAudit(
            scene: scene, project: override ?? project, options: options.decoded(as: LayoutAudit.Options.self))
    }

    private func label(_ id: String) -> Node {
        Node(
            id: id, type: "text",
            props: [
                "x": .value(100), "y": .value(80), "size": .value(40), "text": .value("Hello"),
                "font": .value("$body"), "color": .value("$fg"),
            ])
    }

    @Test func oneFrameExcursionIncludesParentAndUsesSceneClock() throws {
        let child = Node(
            id: "panel", type: "shape", parent: "pan",
            props: [
                "width": .value(50), "height": .value(20), "y": .value(60),
            ])
        let parent = Node(
            id: "pan", type: "group",
            props: [
                "x": try Prop(json: ["k": [[0, 100], [0.65, 100], [0.7, 185], [0.75, 100]]])
            ])
        var scene = Scene(id: "s", duration: 0.98, nodes: [child, parent])
        scene.fps = 20
        scene.size = [200, 400]
        let audit = try check(scene, ["insets": [10, 10, 15, 10], "allLayers": true])
        #expect(audit.frameCount == 20)
        #expect(audit.findings["panel right"]?.frame == 14)
        #expect(audit.findings["panel right"]?.detail.contains("25px") == true)
        #expect(audit.bounds["panel"]?.maxX == 210)
        scene.nodes[1].end = 0.7
        #expect(try check(scene, ["allLayers": true]).passed)
    }

    @Test func realInkSeesActiveLanguageRichRunsAndScaledAncestors() throws {
        var text = label("label")
        text.parent = "card"
        var scene = Scene(
            id: "s", duration: 1,
            nodes: [
                Node(id: "card", type: "group", props: ["scale": .value(0.5)]), text,
            ])
        let audit = try check(scene, ["minSize": 21])
        #expect(audit.smallestType == 20)
        #expect(audit.findings["label type"] != nil)
        var project = self.project
        project.languages["en-GB"] = LanguageVariant()
        project.language = "en-GB"
        project.languages["en-GB"]?.text["Hello"] = String(repeating: "Long translated name ", count: 8)
        #expect(try check(scene, project: project).findings["label right"] != nil)
        scene.nodes[1].props["runs"] = .value([["text": "Total "], ["text": "net", "size": 24]])
        #expect(try check(scene).smallestType == 12)
    }

    @Test func comparesRowsIncludingSelfAndOptionalGroupPairs() throws {
        var first = label("a")
        first.props["text"] = .value("Wide heading\nI")
        var second = label("b")
        second.props["x"] = .value(170)
        second.props["y"] = .value(124)
        var scene = Scene(id: "s", duration: 1, nodes: [first, second])
        #expect(try check(scene).passed)
        scene.nodes[0].props["lineHeight"] = .value(0.4)
        #expect(try check(scene).findings["a lines"] != nil)
        scene.nodes[0] = first
        scene.nodes += [
            Node(id: "badge", type: "shape", parent: "art", props: ["width": .value(30), "height": .value(30)]),
            Node(id: "art", type: "group", props: ["x": .value(190), "y": .value(135)]),
        ]
        #expect(try check(scene).passed)
        #expect(try check(scene, ["separate": [["art", "b"]]]).findings["art + b"] != nil)
        scene.nodes[1].props["y"] = .value(80)
        #expect(try check(scene).findings["a + b"] != nil)
    }

    @Test func detectsBlankStateWithoutPenalizingLeadInTailOrCleanCut() throws {
        var off = label("off"), on = label("on")
        off.start = 0.25
        off.end = 0.5
        on.start = 0.5
        on.end = 0.92
        var scene = Scene(id: "s", duration: 1, nodes: [off, on])
        let rules: JSONValue = ["continuous": [["off", "on"]]]
        #expect(try check(scene, rules).passed)
        scene.nodes[1].parent = "p"
        scene.nodes.append(
            Node(
                id: "p", type: "group",
                props: [
                    "opacity": try Prop(json: ["k": [[0, 0], [0.5, 0], [0.75, 1]]])
                ]))
        let blank = try check(scene, rules).findings["off / on"]
        #expect(blank?.frame == 6)
        #expect(blank?.detail.contains("2 frames") == true)
        scene.nodes[1].props["color"] = .value("$fg@25")
        #expect(try check(scene, rules).findings["on continuity"] != nil)
    }

    @Test func checksAuthoredColorsFontsAndOverridesWithoutFlaggingTweenShades() throws {
        var scene = Scene(id: "s", duration: 1, nodes: [label("t")])
        scene.nodes[0].props["color"] = try Prop(json: ["k": [[0, "$accent@65"], [1, "$muted"]]])
        let options: JSONValue = ["brand": true]
        #expect(try check(scene, options).passed)
        scene.theme = ["accent": "#FF22AA", "body": "Helvetica"]
        scene.nodes.append(
            Node(
                id: "card", type: "shape",
                props: [
                    "fill": .value(["linear": [0, 0, 1, 0], "stops": [[0, "$fg"], [1, "#EC5800"]]])
                ]))
        let audit = try check(scene, options)
        #expect(audit.brand.count == 3)
        #expect(audit.summary.contains("#FF22AA"))
        #expect(audit.summary.contains("#EC5800"))
        #expect(audit.summary.contains("font Helvetica"))
    }

    @Test func recurringStyleAndLineBudgetCheckedEvenWhenShotsNeverOverlap() throws {
        var a = label("one"), b = label("two")
        a.end = 0.5
        b.start = 0.5
        b.props["size"] = .value(36)
        b.props["text"] = .value("Another\nline")
        let scene = Scene(id: "s", duration: 1, nodes: [a, b])
        let audit = try check(
            scene, ["typeRules": [["ids": ["one", "two"], "minSize": 38, "sameSize": true, "maxLines": 1]]])
        #expect(audit.findings["two style"]?.frame == 6)
        #expect(audit.findings["two wrap"] != nil)
        #expect(audit.findings["two type"] != nil)
    }

    @Test func missingAssetCannotPassOnDeclaredDimensionsAlone() throws {
        let image = Node(
            id: "logo", type: "image",
            props: [
                "src": .value("missing.png"),
                "width": .value(40), "height": .value(40), "x": .value(40), "y": .value(40),
            ])
        let scene = Scene(id: "s", duration: 1, nodes: [label("copy"), image])
        #expect(try check(scene).passed)
        let scan = try check(scene, ["allLayers": true])
        #expect(!scan.passed)
        #expect(scan.summary.contains("logo has no measurable 2D bounds"))
    }

    @Test func rejectsInvalidConstraintsBudgetAndIncompleteScans() throws {
        var scene = Scene(id: "s", duration: 1, nodes: [label("t")])
        for bad: JSONValue in [
            ["insets": [600, 4, 0, 0]], ["insets": [0, -1, 0, 0]], ["insets": [0]],
            ["separate": [["t", "missing"]]], ["continuous": [["t", "t"]]], ["minSize": -1],
            ["typeRules": [["ids": ["t", "t"], "maxLines": 1]]],
        ] {
            #expect(throws: (any Error).self) { try check(scene, bad) }
        }
        scene.duration = 601
        #expect(throws: (any Error).self) { try check(scene) }
        scene.duration = 1
        scene.nodes[0].props["3d"] = .value(true)
        let audit = try check(scene)
        #expect(!audit.passed)
        #expect(!audit.limits.isEmpty)
    }
}

extension LayoutAuditTests {
    @Test func imageSwapsCheckVisibilityWithinTheCanvasAndNeedRealMedia() throws {
        let p = try TempProject("Swap")
        defer { p.remove() }
        let assets = p.store.assetsURL
        let png = try #require(ImageData.png(generationImage(64, 64, 1, 0, 0)))
        try png.write(to: assets.appendingPathComponent("card.png"))
        let fields: [String: Prop] = ["x": .value(300), "y": .value(200), "src": .value("card.png")]
        var old = Node(id: "old", type: "image", props: fields)
        old.end = 0.5
        var new = Node(id: "new", type: "image", props: fields)
        new.start = 0.5
        let options: JSONValue = ["continuous": [["old", "new"]]]
        func audit(_ second: Node) throws -> LayoutAudit {
            try LayoutAudit(
                scene: Scene(id: "s", duration: 1, nodes: [old, second]), project: project,
                options: options.decoded(as: LayoutAudit.Options.self), assets: assets)
        }
        let report = try audit(new)
        #expect(report.passed && report.summary.contains("pixel alpha"))
        new.start = 7.0 / 12
        #expect(try audit(new).findings["old / new"]?.frame == 6)
        new.start = 0.5
        new.props["opacity"] = .value(0.49)
        #expect(try !audit(new).passed)
        new.props["opacity"] = nil
        new.props["x"] = .value(-500)
        #expect(try !audit(new).passed)
        new.props["x"] = .value(300)
        new.props["src"] = .value("gone.png")
        #expect(try !audit(new).passed)
        #expect(throws: ModelError.self) { try audit(label("new")) }
    }

    @Test func textChecksKeepAllFramesAndDependenciesOnDenseBackgrounds() throws {
        let background = (0..<900).map { Node(id: "decor\($0)", type: "box") }
        let parent = Node(id: "outer", type: "shape", props: ["x": .value(550)])
        var text = label("caption")
        text.parent = "outer"
        text.start = 99.5
        let scene = Scene(id: "s", duration: 100, nodes: background + [text, parent])
        let scan = try check(scene)
        #expect(scan.frameCount == 1200)
        #expect(scan.findings["caption right"]?.frame == 1194)
        #expect(throws: ModelError.self) { try check(scene, ["allLayers": true]) }
    }
}
