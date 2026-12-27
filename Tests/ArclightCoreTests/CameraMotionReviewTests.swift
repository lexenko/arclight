import Testing

@testable import ArclightCore

@Suite struct CameraMotionReviewTests {
    private func review(
        _ positions: [Double], step: Double = 0.5, ease: Easing = .linear, shake: Bool = false
    ) -> CameraMotionReview? {
        var scene = Scene(id: "track", duration: 4, nodes: [])
        scene.camera = .keys(
            positions.enumerated().map { index, x in
                var p: [String: JSONValue] = ["position": [.number(x), 270, -1000], "target": [.number(x), 270, 0]]
                if shake { p["shake"] = ["amount": 3] }
                return Keyframe(t: Double(index) * step, v: .object(p), ease: ease)
            })
        return CameraMotionReview.inspect(scene, width: 960, height: 540, evaluator: Evaluator())
    }

    @Test func twoAbruptChangesHaveActionableTimes() throws {
        let issue = try #require(review([0, 550, 555, 1080]))
        #expect(issue.first == 0.5)
        #expect(issue.second == 1)
        #expect(issue.note.contains("0.5s"))
    }

    @Test func pansAndSingleStopsAreQuiet() {
        #expect(review([0, 350, 700, 1050]) == nil)
        #expect(review([0, 350, 700, 700, 700]) == nil)
        #expect(review([0, 1, 0, 1]) == nil)
    }

    @Test func excludesCutsExplicitShakeAndDenseSamples() {
        let path: [Double] = [0, 550, 555, 1080]
        #expect(review(path, ease: .hold) == nil)
        #expect(review(path, shake: true) == nil)
        #expect(review(path, step: 1 / 30) == nil)
    }

    @Test func visibilityUsesActualReviewFramesAndDistinguishesFixedGeometry() {
        let object = Node(
            id: "pin", type: "box",
            props: [
                "size": .value([12, 12, 12]), "x": .value(4000), "y": .value(270), "z": .value(0),
            ])
        var scene = Scene(id: "track", duration: 3, nodes: [object])
        let a: JSONValue = ["position": [0, 270, -1000], "target": [0, 270, 0]]
        let b: JSONValue = ["position": [4000, 270, -1000], "target": [4000, 270, 0]]
        func issues(_ scene: Scene, frames: [Double]) -> [SceneIssue] {
            let ev = Evaluator()
            return SceneCritic.checkSpace(
                scene, samples: [(0, ev.evaluate(scene, T: 0))],
                width: 960, height: 540, evaluator: ev, rendered: frames
            ).filter { $0.category == .space }
        }
        scene.camera = .value(a)
        #expect(issues(scene, frames: [1]).contains { $0.severity == .error && $0.node == "pin" })
        scene.camera = .keys([Keyframe(t: 0, v: a), Keyframe(t: 1, v: b), Keyframe(t: 2, v: a)])
        #expect(issues(scene, frames: []).contains { $0.severity == .warning && $0.message.contains("pin") })
        #expect(issues(scene, frames: [1]).isEmpty)
    }
}
