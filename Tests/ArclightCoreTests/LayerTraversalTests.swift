import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite struct LayerTraversalTests {
    @Test func deeplyNestedSceneFiltersAndCollapsesWithoutRecursiveDescent() {
        let nodes = (0..<5000).map { i in
            Node(id: "layer\(i)", type: "group", parent: i == 0 ? nil : "layer\(i - 1)")
        }
        let scene = Scene(id: "s", nodes: nodes)
        let rows = LayerTree.rows(
            scene, selection: nil, collapsed: ["layer1"], filter: "layer4999",
            pinned: false, soloIds: ["layer40"])
        #expect(rows.count == 5000)
        #expect(rows.last?.depth == 4999)
        #expect(rows.last?.soloVisible == true)
        #expect(rows.first?.soloVisible == false)
        let folded = LayerTree.rows(scene, selection: nil, collapsed: ["layer1"], pinned: false)
        #expect(folded.map(\.id) == ["layer0", "layer1"])
        #expect(folded.last?.childCount == 1)
    }

    @Test func aFilteredRowKeepsAllChildrenAndAncestorFlags() {
        let scene = Scene(
            id: "s",
            nodes: [
                Node(id: "leaf", type: "shape", parent: "branch"),
                Node(id: "root", type: "group", props: ["_locked": .value(true)]),
                Node(id: "other", type: "shape", parent: "root"),
                Node(id: "branch", type: "group", parent: "root"),
            ])
        let rows = LayerTree.rows(
            scene, selection: nil, collapsed: ["root"], filter: "leaf", pinned: false, soloIds: ["branch"])
        #expect(rows.map(\.id) == ["root", "branch", "leaf"])
        #expect(rows.map(\.childCount) == [2, 1, 0])
        #expect(rows.map(\.lockedByParent) == [false, true, true])
        #expect(rows.map(\.soloVisible) == [false, true, true])
    }

    @Test func bulkLockRulesMatchIndividualLookupsForDamagedAndReorderedScenes() {
        let variants: [String?] = [nil, "a", "b", "c", "missing", "@camera"]
        for a in variants {
            for b in variants {
                for mask in 0..<8 {
                    var nodes = [
                        Node(id: "b", type: "shape", parent: b),
                        Node(id: "a", type: "group", parent: a),
                        Node(id: "c", type: "shape", parent: "a"),
                        Node(id: "@camera", type: "group"),
                        Node(id: "b", type: "shape", parent: "a", props: ["_locked": .value(true)]),
                    ]
                    for i in 0..<3 where mask & (1 << i) != 0 { nodes[i].props["_locked"] = .value(true) }
                    let scene = Scene(id: "locks", nodes: nodes)
                    let locks = LayerLocks(scene)
                    for id in ["a", "b", "c", "@camera", "@look", "missing"] {
                        let chain = [id] + LayerTree.ancestors(scene, id)
                        let expected = LayerTree.isPinned(id) || chain.contains { scene.node($0)?.layerLocked == true }
                        #expect(locks.contains(id) == expected)
                    }
                }
            }
        }
    }

    @Test func lockIndexBelongsToOneSnapshotAndHandlesDeepTreesIteratively() {
        var scene = Scene(
            id: "locks",
            nodes: (0..<5000).map { i in
                Node(id: "n\(i)", type: "group", parent: i == 0 ? nil : "n\(i-1)")
            })
        scene.nodes[5].props["_locked"] = .value(true)
        let locked = LayerLocks(scene)
        scene.nodes[5].props["_locked"] = nil
        #expect(!locked.contains("n4"))
        #expect(locked.contains("n5"))
        #expect(locked.contains("n4999"))
        #expect(!LayerLocks(scene).contains("n4999"))
    }

    @Test func dragHitTestingRejectsInvalidGeometry() {
        let scene = Scene(id: "s", nodes: [Node(id: "a", type: "shape"), Node(id: "b", type: "shape")])
        let rows = LayerTree.rows(scene, selection: nil, pinned: false)
        for y in [CGFloat.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            #expect(LayerTree.dropZone(scene, rows: rows, y: y, rowH: 20, collapsed: [], dragging: ["b"]) == nil)
        }
    }

    @Test(.requiresMetal) func bulkFlagsMatchTheDocumentAndUndoTogether() throws {
        let scene = Scene(
            id: "s", duration: 4,
            nodes: [
                Node(id: "top", type: "group"), Node(id: "child", type: "group", parent: "top"),
                Node(id: "leaf", type: "shape", parent: "child"), Node(id: "other", type: "shape"),
            ])
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        doc.setLocked(["top", "other", "other"], true)
        doc.toggleSolo(["child"])
        for row in doc.layerRows(pinned: false) {
            #expect(row.soloVisible == doc.isSoloVisible(row.id))
            #expect((row.lockedByParent || row.node.layerLocked) == doc.isLocked(row.id))
        }
        doc.setHidden(["leaf", "other"], true)
        #expect(doc.scene.nodes.filter { $0.props["visible"] == .value(false) }.count == 2)
        doc.undo()
        #expect(doc.scene.nodes.allSatisfy { $0.props["visible"] == nil })
        #expect(doc.isLocked("leaf"))
        doc.undo()
        #expect(!doc.isLocked("leaf") && !doc.isLocked("other"))
    }
}
