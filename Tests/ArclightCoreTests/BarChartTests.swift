import Foundation
import Testing

@testable import ArclightCore

@Suite struct BarChartTests {
    private var scene: Scene {
        let bar = Node(
            id: "bar", type: "shape",
            props: [
                "x": .value(300), "y": .value(180), "width": .value(32), "height": .value(32),
                "fill": .value("$accent"),
            ])
        let label = Node(
            id: "label", type: "text",
            props: [
                "x": .value(300), "y": .value(140), "size": .value(28), "text": .value("0%"),
            ])
        return Scene(id: "chart", duration: 2, nodes: [bar, label])
    }

    private func scale(_ vertical: Bool = false) -> [String: JSONValue] {
        [
            "zero": vertical ? 480 : 80, "end": vertical ? 80 : 880, "maximum": 80, "vertical": .bool(vertical),
            "decimals": 1, "suffix": "%", "rows": [["bar": "bar", "label": "label", "value": 51.5]],
        ]
    }

    private func op(_ vertical: Bool = false) -> JSONValue {
        .object(scale(vertical).merging(["op": "bars", "grow": 1, "labelGap": 18]) { _, v in v })
    }

    private func audit(_ scene: Scene, _ vertical: Bool = false) throws -> LayoutAudit {
        let bars = scale(vertical).merging(["from": 1]) { _, v in v }
        let raw: JSONValue = ["bars": .object(bars)]
        return try LayoutAudit(
            scene: scene, project: Project(name: "t", size: [960, 540]),
            options: raw.decoded(as: LayoutAudit.Options.self))
    }

    @Test(arguments: [false, true]) func pinnedEdgeAndLabelAreGeneratedFromOneValue(vertical: Bool) throws {
        let result = try SceneOps.apply([op(vertical)], to: scene)
        #expect(result.changed == ["bar", "label"])
        #expect(result.scene.node("label")?.props["text"] == .value("51.5%"))
        let evaluator = Evaluator()
        var prior = -1.0
        for f in 0...30 {
            let pair = evaluator.evaluate(result.scene, T: Double(f) / 30)
            let bounds = try #require(SceneCritic.screenBounds(pair[0], evaluator: evaluator))
            let length = vertical ? bounds.height : bounds.width
            let fixed = vertical ? bounds.maxY : bounds.minX
            #expect(abs(fixed - (vertical ? 480 : 80)) < 0.001)
            #expect(length > prior)
            #expect((vertical ? bounds.width : bounds.height) == 32)
            prior = length
        }
        #expect(near(prior, vertical ? 257.5 : 515))
        let label = result.scene.nodes[1]
        #expect(label.props[vertical ? "y" : "x"]?.json.double == (vertical ? 204.5 : 613))
        let check = try audit(result.scene, vertical)
        #expect(check.passed)
        #expect(check.checkedBarFrames == 30)
    }

    @Test func counterSurvivesCorrectionsAndWrongLabelsDoNotHideWrongEdges() throws {
        var source = scene
        source.nodes[1].props["text"] = .value("{v}%")
        source.nodes[1].props["value"] = .value(21)
        var updated = try SceneOps.apply([op()], to: source).scene
        #expect(updated.nodes[1].props["value"] == .value(51.5))
        #expect(updated.nodes[1].props["text"] == .value("{v}%"))
        #expect(try audit(updated).passed)
        updated.nodes[1].props["value"] = .value(51.6)
        updated.nodes[0].props["x"] = try Prop(json: ["k": [[0, 337.5], [1.2, 337.5], [1.3, 339], [1.4, 337.5]]])
        let wrong = try audit(updated)
        #expect(wrong.findings["bar bar label"]?.detail.contains("51.6%") == true)
        #expect(wrong.findings["bar bar"]?.frame == 39)
        updated.nodes[1].end = 1
        #expect(try audit(updated).findings["bar bar label"]?.detail.contains("missing") == true)
    }

    @Test func rejectsZeroScaleLabelEvenWhenAnotherTextLayerIsVisible() throws {
        var s = try SceneOps.apply([op()], to: scene).scene
        s.nodes[1].props["scale"] = .value(0)
        s.nodes.append(
            Node(id: "credit", type: "text", props: ["text": .value("Sample"), "x": .value(40), "y": .value(50)]))
        #expect(try audit(s).findings["bar bar label"]?.detail.contains("missing") == true)
    }

    @Test func rejectsAmbiguousOrLossyDataAndTransformedMarks() throws {
        for values: [String: JSONValue] in [
            ["decimals": 0], ["end": 80], ["maximum": 20], ["rows": []], ["grow": 2], ["grow": -1],
            ["labelgap": 20], ["rows": [["bar": "bar", "label": "label", "value": 51.5, "colour": "red"]]],
        ] {
            let invalid = JSONValue.object(op().object!.merging(values) { _, v in v })
            #expect(throws: (any Error).self) { try SceneOps.apply([invalid], to: scene) }
        }
        var rotated = scene
        rotated.nodes[0].props["rotation"] = .value(90)
        #expect(throws: (any Error).self) { try SceneOps.apply([op()], to: rotated) }
        var shifted = try SceneOps.apply([op()], to: scene).scene
        shifted.nodes.append(Node(id: "offset", type: "group", props: ["x": .value(20)]))
        shifted.nodes[0].parent = "offset"
        #expect(try audit(shifted).findings["bar bar"] != nil)
    }
}
