import Foundation
import Testing

@testable import ArclightCore

@Suite struct EvaluatorLifetimeTests {
    private let scene = Scene(
        id: "s",
        nodes: [
            Node(id: "crowd", type: "repeater", props: ["cols": .value(2), "rows": .value(3)]),
            Node(id: "counter", type: "text", props: ["value": .expr("instanceCount('crowd')")]),
        ])

    @Test func evaluatingAFrameDoesNotKeepItsEngineAlive() throws {
        weak var released: Evaluator?
        weak var engine: ExprEngine?
        try autoreleasepool {
            let evaluator = Evaluator()
            released = evaluator
            engine = evaluator.expr
            let counter = try #require(evaluator.evaluate(scene, T: 0).last)
            #expect(counter.props["value"]?.double == 6)
        }
        #expect(released == nil)
        #expect(engine == nil)
    }

    @Test func aSharedExpressionEngineDoesNotOwnTheLastEvaluator() {
        let shared = ExprEngine()
        weak var released: Evaluator?
        autoreleasepool {
            let evaluator = Evaluator(expr: shared)
            released = evaluator
            _ = evaluator.evaluate(scene, T: 0)
        }
        #expect(released == nil)
        #expect(shared.litProvider?("crowd").total == 0)
        let next = Evaluator(expr: shared)
        _ = next.evaluate(Scene(id: "empty"), T: 1)
        #expect(shared.litProvider?("crowd").total == 0)
    }

    @Test func lateExpressionsSeeOnlyTheMostRecentFrame() {
        let evaluator = Evaluator()
        var first = scene
        first.nodes.removeLast()
        first.nodes[0].end = 0.4
        first.nodes[0].props["instance"] = .value(["lit": ["expr": "i % 2"]])
        let value = Prop.expr("litCount('crowd') + instanceCount('crowd')")
        _ = evaluator.evaluate(first, T: 0)
        #expect(evaluator.sceneValue(value, first, T: 0) == .number(9))
        _ = evaluator.evaluate(first, T: 0.8)
        #expect(evaluator.sceneValue(value, first, T: 0.8) == .number(0))
    }

    @Test func recursiveRepeaterStatsHaveAFiniteFallbackAndCacheTheCompletedResult() {
        let evaluator = Evaluator()
        var frame = scene
        frame.nodes[0].props["instance"] = .value(["lit": ["expr": "litCount('crowd') == 0"]])
        _ = evaluator.evaluate(frame, T: 0)
        #expect(evaluator.expr.litProvider?("crowd").lit == 6)
        #expect(evaluator.expr.litProvider?("crowd").total == 6)
    }
}
