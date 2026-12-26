import Testing

@testable import ArclightCore

@Suite struct LayerMoveTests {
    private let ids = ["a", "b", "c", "d", "e", "f", "g"]

    private func move(_ id: String, after: String) -> JSONValue {
        ["op": "move", "id": .string(id), "after": .string(after)]
    }

    private func compare(_ ops: [JSONValue], in scene: Scene) throws {
        var reference = scene
        var expected = [String]()
        var summary = [String]()
        for op in ops {
            let step = try SceneOps.apply([op], to: reference)
            reference = step.scene
            for id in step.changed where !expected.contains(id) { expected.append(id) }
            summary.append(step.summary)
        }
        let result = try SceneOps.apply(ops, to: scene)
        #expect(result.scene == reference)
        #expect(result.changed == expected)
        #expect(result.summary == summary.joined(separator: "; "))
    }

    @Test func chainedMovesMatchIndependentCommandsAtEveryInsertionPoint() throws {
        let scene = Scene(id: "s", nodes: ids.map { Node(id: $0, type: "shape") })
        for start in ids.indices {
            for stride in 1..<ids.count {
                let order = ids.indices.map { ids[(start + $0 * stride) % ids.count] }
                for position in 0...ids.count {
                    let first: JSONValue = ["op": "move", "id": .string(order[0]), "index": .number(Double(position))]
                    let moves = zip(order, order.dropFirst()).map { move($1, after: $0) }
                    try compare([first] + moves, in: scene)
                }
            }
        }
    }

    @Test func aNewAnchorRepeatedIDOrOtherOperationEndsTheBlock() throws {
        let scene = Scene(id: "s", nodes: ids.map { Node(id: $0, type: "shape") })
        let ops: [JSONValue] = [
            ["op": "move", "id": "a", "before": "g"], move("c", after: "a"), move("e", after: "c"),
            move("a", after: "e"), move("g", after: "a"),
            ["op": "move", "id": "d", "before": "e", "after": "g"],
            ["op": "set", "id": "e", "x": 12],
            move("d", after: "g"), move("e", after: "d"), move("c", after: "e"),
        ]
        try compare(ops, in: scene)
        var duplicate = scene
        duplicate.nodes.append(Node(id: "c", type: "group"))
        try compare(ops, in: duplicate)
    }

    @Test func invalidFollowersKeepTheOriginalErrorIndex() {
        let scene = Scene(id: "s", nodes: ids.map { Node(id: $0, type: "shape") })
        let prefix = [move("a", after: "f"), move("b", after: "a"), move("c", after: "b")]
        for invalid in [move("missing", after: "c"), move("c", after: "c"), move("d", after: "missing")] {
            do {
                _ = try SceneOps.apply(prefix + [invalid], to: scene)
                Issue.record("Invalid move succeeded")
            } catch {
                #expect(String(describing: error).contains("op 3 (move)"))
            }
        }
    }
}
