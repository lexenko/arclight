import Foundation

extension SceneOps {
    private static func ids(_ o: [String: JSONValue]) throws -> [String] {
        if let a = o["ids"]?.array { return a.compactMap(\.string) }
        if let id = o["id"]?.string { return [id] }
        throw ModelError.invalid("needs 'id' or 'ids'")
    }

    static func index(_ s: Scene, _ id: String) throws -> Int {
        guard let i = s.nodes.firstIndex(where: { $0.id == id }) else { throw ModelError.notFound("node '\(id)'") }
        return i
    }

    private static func insertionIndex(_ o: [String: JSONValue], _ s: Scene) throws -> Int {
        if let b = o["before"]?.string { return try index(s, b) }
        if let a = o["after"]?.string { return try index(s, a) + 1 }
        if let i = o["index"]?.double { return try SafeNumber.clampedInt(i, "index", to: 0...s.nodes.count) }
        return s.nodes.count
    }

    public static func decodeNode(_ v: JSONValue) throws -> Node {
        try v.decoded(as: Node.self)
    }

    private static func merge(_ fields: [String: JSONValue], into n: inout Node) throws {
        for (k, v) in fields where k != "op" && k != "id" && k != "ids" && k != "as" {
            switch k {
            case "type":
                guard let t = v.string else { throw ModelError.invalid("type must be a string") }
                n.type = t
            case "parent": n.parent = v.string
            case "name": n.name = v.string
            case "in": n.start = v.double
            case "out": n.end = v.double
            default:
                if case .null = v { n.props[k] = nil } else { n.props[k] = try Prop(json: v) }
            }
        }
    }

    static func add(_ o: [String: JSONValue], in s: inout Scene) throws -> [String] {
        guard let nv = o["node"] else { throw ModelError.invalid("needs 'node'") }
        let n = try decodeNode(nv)
        if s.nodes.contains(where: { $0.id == n.id }) { throw ModelError.invalid("id '\(n.id)' already exists") }
        s.nodes.insert(n, at: try insertionIndex(o, s))
        return [n.id]
    }

    static func move(_ o: [String: JSONValue], in s: inout Scene) throws -> [String] {
        guard let id = o["id"]?.string else { throw ModelError.invalid("needs 'id'") }
        let n = s.nodes.remove(at: try index(s, id))
        s.nodes.insert(n, at: try insertionIndex(o, s))
        return [id]
    }

    /// A drag emits "move B after A, C after B, …". Once A is placed,
    /// the distinct followers can be removed and spliced back as one block.
    /// Leave ambiguous or invalid moves to the single-operation path so the
    /// caller reports the same failing command and observes the same order.
    static func moveFollowers(
        _ ops: ArraySlice<JSONValue>, after anchor: String, in scene: inout Scene
    ) -> [String] {
        guard ops.count >= 2 else { return [] }
        var ids: [String] = []
        var moving = Set<String>()
        for op in ops {
            guard let fields = op.object, fields["op"]?.string == "move",
                fields["before"]?.string == nil, fields["after"]?.string == (ids.last ?? anchor),
                let id = fields["id"]?.string, id != anchor, moving.insert(id).inserted
            else { break }
            ids.append(id)
        }
        guard ids.count >= 2 else { return [] }
        let positions = scene.nodes.indicesByID
        guard positions.count == scene.nodes.count else { return [] }
        let block = ids.compactMap { id in positions[id].map { scene.nodes[$0] } }
        guard block.count == ids.count else { return [] }
        var remaining = scene.nodes.filter { !moving.contains($0.id) }
        guard let index = remaining.firstIndex(where: { $0.id == anchor }) else { return [] }
        remaining.insert(contentsOf: block, at: index + 1)
        scene.nodes = remaining
        return ids
    }

    static func set(_ o: [String: JSONValue], in scene: inout Scene) throws -> [String] {
        try edit(ids(o), in: &scene) { try merge(o, into: &$0) }
    }

    static func shift(_ o: [String: JSONValue], in scene: inout Scene) throws -> [String] {
        let targets = try ids(o)
        guard let by = o["by"]?.double else { throw ModelError.invalid("needs 'by' (seconds)") }
        return try edit(targets, in: &scene) { node in
            node.start = (node.start ?? 0) + by
            if let end = node.end { node.end = end + by }
        }
    }

    /// Bulk edits preserve request order, including repeated shifts of the same layer.
    private static func edit(
        _ ids: [String], in scene: inout Scene, change: (inout Node) throws -> Void
    ) throws -> [String] {
        guard ids.count > 1 else {
            if let id = ids.first {
                let i = try index(scene, id)
                try change(&scene.nodes[i])
            }
            return ids
        }
        let positions = scene.nodes.indicesByID
        for id in ids {
            guard let i = positions[id] else { throw ModelError.notFound("node '\(id)'") }
            try change(&scene.nodes[i])
        }
        return ids
    }

    static func remove(_ o: [String: JSONValue], in scene: inout Scene) throws -> [String] {
        let order = try NodeHierarchy(scene.nodes).subtreeIndices(ids(o))
        let removed = order.map { scene.nodes[$0].id }
        let gone = Set(removed)
        scene.nodes.removeAll { gone.contains($0.id) }
        return removed
    }

    static func duplicate(_ o: [String: JSONValue], in scene: inout Scene) throws -> [String] {
        guard let id = o["id"]?.string, let newID = o["as"]?.string else {
            throw ModelError.invalid("needs id and 'as'")
        }
        let hierarchy = NodeHierarchy(scene.nodes)
        let positions = hierarchy.positions
        if positions[newID] != nil { throw ModelError.invalid("id '\(newID)' already exists") }
        let order = try hierarchy.subtreeIndices([id])
        guard let first = order.first else { throw ModelError.notFound("node '\(id)'") }
        var root = scene.nodes[first]
        root.id = newID
        try merge(o, into: &root)
        var copies = [root]
        var rename = [id: newID]
        for i in order.dropFirst() {
            var child = scene.nodes[i]
            let copyID = "\(child.id)-\(newID)"
            if positions[copyID] != nil { throw ModelError.invalid("id '\(copyID)' already exists") }
            rename[child.id] = copyID
            child.id = copyID
            child.parent = child.parent.flatMap { rename[$0] }
            copies.append(child)
        }
        if let parent = scene.nodes[first].parent, rename[parent] != nil {
            throw ModelError.invalid("parent cycle at '\(id)'")
        }
        scene.nodes.insert(contentsOf: copies, at: try insertionIndex(o, scene))
        return copies.map(\.id)
    }
}
