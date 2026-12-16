import Testing
import simd

@testable import ArclightCore

struct TextLayoutInputTests {
    private func input(_ props: [String: JSONValue]) -> TextLayoutInput {
        let node = EvalNode(
            node: Node(id: "label", type: "text"), world: matrix_identity_float4x4, opacity: 1, t: 0, props: props)
        return TextLayoutInput(node, evaluator: Evaluator())
    }

    @Test func layoutKeyPreservesBoundariesAndOptionalTracking() {
        let a = input(["text": "one|two", "font": "three"])
        let b = input(["text": "one", "font": "two|three"])
        let inherited = input(["runs": [["text": "label"]]])
        let explicit = input(["runs": [["text": "label", "tracking": -1]]])
        #expect(Set([a, b, inherited, explicit]).count == 4)
    }

    @Test func styledRunsFollowTheSameCaseAndWrappingRules() {
        let value = input(["uppercase": true, "maxWidth": 80, "runs": [["text": "hello world", "size": 24]]])
        #expect(value.runs?.first?.text == "HELLO WORLD")
        #expect(value.layout().lines.count > 1)
    }

    @Test func countUpPrecisionIsBoundedBeforeIntegerConversion() {
        let value = input(["text": "{v}", "value": 1.25, "decimals": .number(1e80)])
        #expect(value.text == "1.250000")
    }
}
