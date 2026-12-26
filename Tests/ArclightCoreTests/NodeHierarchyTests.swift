import Testing

@testable import ArclightCore

@Suite struct NodeHierarchyTests {
    @Test func copyingAndDrawingUseTheirOwnOrdersAndKeepMultipleRoots() throws {
        let nodes = [
            Node(id: "leaf", type: "text", parent: "child"),
            Node(id: "root", type: "group"),
            Node(id: "other", type: "shape"),
            Node(id: "child", type: "group", parent: "root"),
            Node(id: "right", type: "shape", parent: "root"),
        ]
        let hierarchy = NodeHierarchy(nodes)
        #expect(try hierarchy.subtreeIndices(["root", "child", "other"]) == [1, 3, 4, 0, 2])
        #expect(hierarchy.subtreeInDrawOrder("root") == ["leaf", "root", "child", "right"])
        #expect(hierarchy.subtreeInDrawOrder("unknown").isEmpty)
        #expect(throws: ModelError.self) { try hierarchy.subtreeIndices(["unknown"]) }
    }

    @Test func malformedHierarchyDoesNotRevisitACycleOrLoseDuplicateDrawEntries() throws {
        let nodes = [
            Node(id: "a", type: "group", parent: "b"),
            Node(id: "b", type: "group", parent: "a"),
            Node(id: "a", type: "shape"),
            Node(id: "orphan", type: "shape", parent: "missing"),
            Node(id: "self", type: "group", parent: "self"),
        ]
        let hierarchy = NodeHierarchy(nodes)
        #expect(try hierarchy.subtreeIndices(["a", "b"]) == [0, 1])
        #expect(hierarchy.node("a")?.type == "group")
        #expect(hierarchy.subtreeInDrawOrder("a") == ["a", "b", "a"])
        #expect(hierarchy.parent(of: nodes[3]) == nil)
        #expect(hierarchy.parent(of: nodes[4]) == nil)
    }
}
