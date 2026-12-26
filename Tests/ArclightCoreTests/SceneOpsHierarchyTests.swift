import Testing

@testable import ArclightCore

@Suite struct SceneOpsHierarchyTests {
    private var tree: Scene {
        Scene(
            id: "s", duration: 3,
            nodes: [
                Node(id: "root", type: "group"),
                Node(id: "left", type: "group", parent: "root"),
                Node(id: "a", type: "shape", parent: "left"),
                Node(id: "right", type: "group", parent: "root"),
                Node(id: "b", type: "shape", parent: "right"),
                Node(id: "c", type: "shape", parent: "right"),
                Node(id: "other", type: "group"),
            ])
    }

    @Test func duplicatePreservesSiblingOrderAndRemapsAllParents() throws {
        let copy: JSONValue = ["op": "duplicate", "id": "root", "as": "two", "before": "other"]
        let result = try SceneOps.apply([copy], to: tree)
        let expected = ["two", "left-two", "right-two", "b-two", "c-two", "a-two"]
        #expect(result.changed == expected)
        #expect(result.summary == "duplicate two,left-two,right-two…")
        #expect(result.scene.nodes.dropFirst(6).map(\.id) == expected + ["other"])
        #expect(result.scene.node("a-two")?.parent == "left-two")
        #expect(result.scene.node("b-two")?.parent == "right-two")
        #expect(result.scene.node("right-two")?.parent == "two")
    }

    @Test func overlappingRootsAreReportedInFirstVisitOrder() throws {
        let remove: JSONValue = ["op": "remove", "ids": ["right", "root", "left", "right"]]
        let result = try SceneOps.apply([remove], to: tree)
        #expect(result.changed == ["right", "b", "c", "root", "left", "a"])
        #expect(result.scene.nodes.map(\.id) == ["other"])
        #expect(throws: ModelError.self) {
            try SceneOps.apply([["op": "remove", "ids": ["root", "left", "missing"]]], to: tree)
        }
    }

    @Test func cyclicGroupCanBeRemovedButCannotBeCopied() throws {
        for parent in ["root", "left", "b"] {
            let link: JSONValue = ["op": "set", "id": "root", "parent": .string(parent)]
            let remove: JSONValue = ["op": "remove", "id": "root"]
            let repaired = try SceneOps.apply([link, remove], to: tree)
            #expect(repaired.changed == ["root", "left", "right", "b", "c", "a"])
            #expect(repaired.scene.nodes.map(\.id) == ["other"])
            do {
                _ = try SceneOps.apply([link, ["op": "duplicate", "id": "root", "as": "two"]], to: tree)
                Issue.record("Copied a cycle")
            } catch {
                #expect(String(describing: error) == "op 1 (duplicate): parent cycle at 'root'")
            }
        }
    }

    @Test func duplicateRejectsACollidingGeneratedChildID() throws {
        var original = tree
        original.nodes.append(Node(id: "b-two", type: "shape"))
        let copy: JSONValue = ["op": "duplicate", "id": "root", "as": "two"]
        do {
            _ = try SceneOps.apply([copy], to: original)
            Issue.record("Generated a duplicate identifier")
        } catch {
            #expect(String(describing: error) == "op 0 (duplicate): id 'b-two' already exists")
        }
        #expect(original.node("two") == nil)
    }

    @Test func deepTreesAreProcessedIteratively() throws {
        let nodes = (0..<2000).map { i in
            Node(id: "\(i)", type: "group", parent: i == 0 ? nil : "\(i - 1)")
        }
        let scene = Scene(id: "s", duration: 1, nodes: nodes)
        let result = try SceneOps.apply(
            [
                ["op": "duplicate", "id": "0", "as": "copy"],
                ["op": "remove", "ids": ["0", "1", "1999"]],
            ], to: scene)
        #expect(result.scene.nodes.count == nodes.count)
        #expect(result.scene.nodes.last?.parent == "1998-copy")
        #expect(result.changed.count == 4000)
    }

    @Test func bulkEditsKeepRepeatedShiftsAndOnlyReportTheFirstOccurrence() throws {
        let result = try SceneOps.apply(
            [
                ["op": "set", "ids": ["a", "b"], "in": 1, "out": 2],
                ["op": "shift", "ids": ["b", "a", "b"], "by": 0.25],
            ], to: tree)
        #expect(result.scene.node("b")?.start == 1.5)
        #expect(result.scene.node("b")?.end == 2.5)
        #expect(result.scene.node("a")?.start == 1.25)
        #expect(result.changed == ["a", "b"])
        #expect(result.summary == "set a,b; shift b,a,b")
    }

    @Test func generatedSoundNamesAccountForEarlierExplicitIDsAndClearing() throws {
        let sounds: JSONValue = [
            ["src": "a/soft tap.wav"], ["id": "soft-tap-2", "src": "other.wav"],
            ["src": "b/Soft Tap.m4a"], ["src": "soft tap.wav"],
        ]
        let s = try SceneOps.apply([["op": "scene", "sounds": sounds]], to: tree).scene
        #expect(s.sounds?.compactMap(\.id) == ["soft-tap", "soft-tap-2", "soft-tap-3", "soft-tap-4"])
        let clear = try SceneOps.apply([["op": "scene", "sounds": .null]], to: s)
        #expect(clear.scene.sounds == nil)
    }

    @Test func inspectorEditsAndTogglesInheritEaseAndCollapseTheLastKey() throws {
        var scene = tree
        SceneOps.toggleKey(&scene, id: "a", prop: "x", current: 8, localTime: 0)
        SceneOps.setProp(&scene, id: "a", prop: "x", value: 7, localTime: 0, ease: .named("linear"))
        SceneOps.toggleKey(&scene, id: "a", prop: "x", current: 9, localTime: 1.00004)
        guard case .keys(let keys) = scene.node("a")?.props["x"] else { Issue.record("Missing keys"); return }
        #expect(keys.last?.t == 1 && keys.last?.ease == .named("linear"))
        SceneOps.toggleKey(&scene, id: "a", prop: "x", current: 9, localTime: 1)
        SceneOps.toggleKey(&scene, id: "a", prop: "x", current: 7, localTime: 0)
        #expect(scene.node("a")?.props["x"] == .value(7))
    }
}
