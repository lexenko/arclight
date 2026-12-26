import Testing

@testable import ArclightCore

@Suite struct NodeLookupTests {
    @Test func indexesKeepTheFirstLayerEvenWhenItsParentIsNil() {
        let scene = Scene(
            id: "s",
            nodes: [
                Node(id: "a", type: "group"),
                Node(id: "b", type: "group", parent: "a"),
                Node(id: "a", type: "shape", parent: "b"),
            ])
        #expect(scene.nodes.byID["a"] == scene.node("a"))
        #expect(scene.nodes.indicesByID["a"] == 0)
        let parents = scene.nodes.parentsByID
        #expect(parents.keys.contains("a"))
        #expect((parents["a"] ?? nil) == nil)
        #expect((parents["b"] ?? nil) == "a")
        #expect(Validator.validate(scene).map(\.description) == ["a: duplicate id", "a: parent cycle"])
    }

    @Test func cycleDiagnosticsMatchAnIndependentWalkOfEverySmallParentGraph() {
        let choices: [String?] = [nil, "a", "b", "c", "missing"]
        for ids in [["a", "b", "c"], ["a", "b", "a"], ["a", "a", "a"]] {
            for a in choices {
                for b in choices {
                    for c in choices {
                        let nodes = zip(ids, [a, b, c]).map { Node(id: $0, type: "group", parent: $1) }
                        let scene = Scene(id: "s", nodes: nodes)
                        let expected = nodes.filter { node in
                            var id = node.parent
                            var seen = Set<String>()
                            while let next = id, seen.insert(next).inserted {
                                if next == node.id { return true }
                                id = scene.node(next)?.parent
                            }
                            return false
                        }.map(\.id)
                        let issues = Validator.validate(scene).filter { $0.message == "parent cycle" }
                        #expect(issues.compactMap(\.node) == expected)
                    }
                }
            }
        }
    }

    @Test func deepTailIsNotReportedAsPartOfTheCycle() {
        var nodes = (0..<2000).map { Node(id: "\($0)", type: "group", parent: "\($0 + 1)") }
        nodes[1999].parent = "1998"
        let issues = Validator.validate(Scene(id: "s", nodes: nodes))
        #expect(issues.map(\.description) == ["1998: parent cycle", "1999: parent cycle"])
    }

    private func linkedScene() -> Scene {
        var layer = Node(id: "card", type: "group")
        layer.start = 0.5
        var scene = Scene(id: "s", nodes: [layer])
        scene.sounds = ["early", "explicit", "late"].enumerated().map { i, id in
            var clip = AudioRef(src: "tick.wav")
            clip.id = id
            clip.follow = "card"
            clip.offset = 0.25 + Double(i) * 0.25
            return clip
        }
        return scene
    }

    @Test func linkedClipsKeepTheirLeadOrLagUnlessTheOffsetWasAlsoEdited() throws {
        let scene = linkedScene()
        let batch: [JSONValue] = [
            ["op": "shift", "id": "card", "by": -0.5],
            ["op": "sound", "id": "explicit", "offset": 1.75],
            ["op": "sound", "src": "tick.wav", "id": "new", "offset": 0.8, "follow": "card"],
        ]
        let changed = try SceneOps.apply(batch, to: scene).scene
        #expect(changed.sound("early")?.offset == -0.25)
        #expect(changed.sound("late")?.offset == 0.25)
        #expect(changed.sound("explicit")?.offset == 1.75)
        #expect(changed.sound("new")?.offset == 0.8)
        let unlinked = try SceneOps.apply([["op": "remove", "id": "card"]], to: changed).scene
        #expect(unlinked.sounds?.count == 4)
        #expect(unlinked.sounds?.compactMap(\.follow) == [])
        #expect(unlinked.sound("early")?.offset == -0.25)
    }

    @Test func unknownTargetFailsTheBatchEvenForAnAudioOnlyChange() throws {
        let scene = linkedScene()
        let update: JSONValue = ["op": "sound", "id": "early", "follow": "missing"]
        do {
            _ = try SceneOps.apply([update], to: scene)
            Issue.record("Attached to a missing layer")
        } catch {
            #expect(String(describing: error) == "not found: follow layer 'missing'")
        }
        let add: JSONValue = ["op": "add", "node": ["id": "missing", "type": "group"]]
        #expect(try SceneOps.apply([update, add], to: scene).scene.sound("early")?.follow == "missing")
    }
}
