/// An index for one immutable scene snapshot. A scene edit can refer to many
/// roots, so build the child lists once, before mutating any layer.
package struct NodeHierarchy {
    private let nodes: [Node]
    let positions: [String: Int]
    private var children: [String: [Int]] = [:]

    package init(_ nodes: [Node]) {
        self.nodes = nodes
        positions = nodes.indicesByID
        for (i, node) in nodes.enumerated() {
            if let parent = node.parent { children[parent, default: []].append(i) }
        }
    }

    package func node(_ id: String) -> Node? {
        positions[id].map { nodes[$0] }
    }

    package func parent(of node: Node) -> String? {
        guard let parent = node.parent, parent != node.id, positions[parent] != nil else { return nil }
        return parent
    }

    package func children(of id: String) -> [Node] {
        (children[id] ?? []).map { nodes[$0] }
    }

    /// Copy and remove emit siblings in scene order before expanding the
    /// last sibling first. Never visit a layer twice, even in a damaged scene.
    func subtreeIndices(_ roots: [String]) throws -> [Int] {
        var order: [Int] = []
        var seen = Set<String>()
        for id in roots {
            guard let i = positions[id] else { throw ModelError.notFound("node '\(id)'") }
            guard seen.insert(id).inserted else { continue }
            order.append(i)
            var stack = [id]
            while let next = stack.popLast() {
                for child in children[next] ?? [] {
                    let key = nodes[child].id
                    guard seen.insert(key).inserted else { continue }
                    order.append(child)
                    stack.append(key)
                }
            }
        }
        return order
    }

    /// Dragging retains the original draw order, even for interleaved subtrees
    /// or children that precede their parent in the file.
    package func subtreeInDrawOrder(_ id: String) -> [String] {
        guard let indices = try? subtreeIndices([id]) else { return [] }
        if positions.count != nodes.count {
            // An unvalidated scene can still contain duplicate IDs.
            let ids = Set(indices.map { nodes[$0].id })
            return nodes.compactMap { ids.contains($0.id) ? $0.id : nil }
        }
        return indices.sorted().map { nodes[$0].id }
    }
}
