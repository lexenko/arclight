import ArclightCore
import Foundation

extension LayerTree {
    enum Drop: Equatable { case above(String), below(String), into(String) }

    static func dropZone(
        _ s: Scene, rows: [TLRow], y: CGFloat, rowH: CGFloat, collapsed: Set<String>, dragging: [String]
    ) -> Drop? {
        let layerRows = rows.filter { $0.prop == nil && !isPinned($0.node.id) }
        guard rowH > 0, let last = layerRows.last, !dragging.isEmpty else { return nil }
        guard y.isFinite, rowH.isFinite, let i = Int(exactly: floor(y / rowH)) else { return nil }
        if i >= rows.count { return blocked(s, last.node.id, dragging) ? nil : .below(last.node.id) }
        guard i >= 0 else { return nil }
        let r = rows[i]
        if isPinned(r.node.id) {
            return blocked(s, layerRows[0].node.id, dragging) ? nil : .above(layerRows[0].node.id)
        }
        let id = r.node.id
        if blocked(s, id, dragging) { return nil }
        if r.prop != nil { return .below(id) }
        let f = (y - CGFloat(i) * rowH) / rowH
        if r.node.type == "group" {
            let expandedWithKids = !collapsed.contains(id) && s.nodes.contains { $0.parent == id }
            if f < 0.28 { return .above(id) }
            if f > 0.72 { return expandedWithKids ? .into(id) : .below(id) }
            return .into(id)
        }
        return f < 0.5 ? .above(id) : .below(id)
    }

    private static func blocked(_ s: Scene, _ target: String, _ dragging: [String]) -> Bool {
        dragging.contains(target) || ancestors(s, target).contains(where: dragging.contains)
    }

    static func moveOps(_ s: Scene, ids: [String], drop: Drop) -> [JSONValue] {
        let roots = topLevel(s, Set(ids))
        guard !roots.isEmpty else { return [] }
        let target: String
        switch drop {
        case .above(let t), .below(let t), .into(let t): target = t
        }
        let hierarchy = NodeHierarchy(s.nodes)
        guard let tn = hierarchy.node(target) else { return [] }
        let block = roots.flatMap(hierarchy.subtreeInDrawOrder)
        guard let head = block.first, !block.contains(target) else { return [] }
        let newParent: String?
        let first: JSONValue
        switch drop {
        case .above(let t):
            newParent = hierarchy.parent(of: tn)
            let anchor = hierarchy.subtreeInDrawOrder(t).last ?? t
            first = ["op": "move", "id": .string(head), "after": .string(anchor)]
        case .below(let t):
            newParent = hierarchy.parent(of: tn)
            let anchor = hierarchy.subtreeInDrawOrder(t).first ?? t
            first = ["op": "move", "id": .string(head), "before": .string(anchor)]
        case .into(let g):
            newParent = g
            let anchor = hierarchy.subtreeInDrawOrder(g).last ?? g
            first = ["op": "move", "id": .string(head), "after": .string(anchor)]
        }
        var ops: [JSONValue] = []
        let reparent = roots.filter { hierarchy.node($0).flatMap { hierarchy.parent(of: $0) } != newParent }
        if !reparent.isEmpty {
            ops.append([
                "op": "set", "ids": .array(reparent.map { .string($0) }),
                "parent": newParent.map { .string($0) } ?? .null,
            ])
        }
        ops.append(first)
        for (prev, id) in zip(block, block.dropFirst()) {
            ops.append(["op": "move", "id": .string(id), "after": .string(prev)])
        }
        return ops
    }

    static func reorderOps(_ s: Scene, id: String, forward: Bool) -> [JSONValue] {
        guard let n = s.node(id) else { return [] }
        let sibs = children(s)[parent(n, in: s) ?? ""] ?? []
        guard let i = sibs.firstIndex(where: { $0.id == id }) else { return [] }
        let j = forward ? i + 1 : i - 1
        guard sibs.indices.contains(j) else { return [] }
        return moveOps(s, ids: [id], drop: forward ? .above(sibs[j].id) : .below(sibs[j].id))
    }

    static func groupOps(_ s: Scene, ids: Set<String>, groupId: String) -> [JSONValue] {
        let roots = topLevel(s, ids)
        guard let top = roots.last else { return [] }
        let hierarchy = NodeHierarchy(s.nodes)
        let parents = Set(roots.map { hierarchy.node($0).flatMap { hierarchy.parent(of: $0) } ?? "" })
        let p = parents.count == 1 ? parents.first! : ""
        var node: [String: JSONValue] = ["id": .string(groupId), "type": "group"]
        if !p.isEmpty { node["parent"] = .string(p) }
        return [
            ["op": "add", "node": .object(node), "after": .string(top)],
            ["op": "set", "ids": .array(roots.map { .string($0) }), "parent": .string(groupId)],
        ]
    }

    static func ungroupOps(_ s: Scene, groups: [String]) -> [JSONValue] {
        var ops: [JSONValue] = []
        let hierarchy = NodeHierarchy(s.nodes)
        for g in groups {
            guard let gn = hierarchy.node(g), gn.type == "group" else { continue }
            let kids = hierarchy.children(of: g)
            let p = hierarchy.parent(of: gn)
            let blockers: Set<String> = ["rotation", "rotationX", "rotationY", "scale", "anchor"]
            let bakeable = !gn.props.keys.contains(where: blockers.contains)
            var offset: [String: Double] = [:]
            if bakeable {
                for k in ["x", "y", "z"] {
                    if case .value(let v)? = gn.props[k], let d = v.double, d != 0 { offset[k] = d }
                }
            }
            for c in kids {
                var op: [String: JSONValue] = [
                    "op": "set", "id": .string(c.id), "parent": p.map { .string($0) } ?? .null,
                ]
                for (k, d) in offset {
                    switch c.props[k] {
                    case nil: op[k] = .number(d)
                    case .value(let v)?: if let x = v.double { op[k] = .number(x + d) }
                    case .keys(let ks)?:
                        op[k] =
                            Prop.keys(
                                ks.map { kf in
                                    var kf = kf; if let x = kf.v.double { kf.v = .number(x + d) }; return kf
                                }
                            ).json
                    case .expr?: break
                    }
                }
                ops.append(.object(op))
            }
            ops.append(["op": "remove", "id": .string(g)])
        }
        return ops
    }
}
