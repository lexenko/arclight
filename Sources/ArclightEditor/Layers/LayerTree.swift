import ArclightCore
import Foundation

enum LayerTree {
    static let cameraId = "@camera"
    static let lookId = "@look"
    static func isPinned(_ id: String) -> Bool { id.hasPrefix("@") }

    static func parent(_ n: Node, in s: Scene) -> String? {
        guard let p = n.parent, p != n.id, s.node(p) != nil else { return nil }
        return p
    }

    static func children(_ s: Scene) -> [String: [Node]] {
        let ids = Set(s.nodes.map(\.id))
        var out: [String: [Node]] = [:]
        for n in s.nodes {
            out[n.parent.flatMap { ids.contains($0) && $0 != n.id ? $0 : nil } ?? "", default: []].append(n)
        }
        return out
    }

    static func ancestors(_ s: Scene, _ id: String) -> [String] {
        var out: [String] = [], seen: Set<String> = [id]
        var cur = s.node(id).flatMap { parent($0, in: s) }
        while let c = cur, seen.insert(c).inserted {
            out.append(c)
            cur = s.node(c).flatMap { parent($0, in: s) }
        }
        return out
    }

    // Build once per bulk operation. Single-row actions can use ancestors without indexing the scene.
    private static func parentsByID(_ scene: Scene) -> [String: String] {
        var parents: [String: String] = [:]
        for node in scene.nodes {
            if let parent = node.parent, parent != node.id { parents[node.id] = parent }
        }
        return parents
    }

    static func subtree(_ scene: Scene, _ id: String) -> [String] {
        subtree(scene, id, childrenByParent: children(scene))
    }

    private static func subtree(_ scene: Scene, _ id: String, childrenByParent: [String: [Node]]) -> [String] {
        var descendants: Set<String> = [id]
        var pending = [id]
        while let current = pending.popLast() {
            for child in childrenByParent[current] ?? [] where descendants.insert(child.id).inserted {
                pending.append(child.id)
            }
        }
        return scene.nodes.compactMap { descendants.contains($0.id) ? $0.id : nil }
    }

    static func topLevel(_ scene: Scene, _ ids: Set<String>) -> [String] {
        guard ids.count > 1 else { return scene.nodes.compactMap { ids.contains($0.id) ? $0.id : nil } }
        let parents = parentsByID(scene)
        let selected = Set(scene.nodes.lazy.map(\.id).filter(ids.contains))
        return scene.nodes.compactMap { node in
            guard selected.contains(node.id) else { return nil }
            var seen: Set<String> = [node.id]
            var current = node.id
            while let parent = parents[current], seen.insert(parent).inserted {
                if selected.contains(parent) { return nil }
                current = parent
            }
            return node.id
        }
    }

    static func matches(_ n: Node, _ query: String) -> Bool {
        matches(n, normalized: query.trimmingCharacters(in: .whitespaces).lowercased())
    }

    private static func matches(_ node: Node, normalized query: String) -> Bool {
        func contains(_ text: String?) -> Bool { text?.lowercased().contains(query) == true }
        if query.isEmpty || contains(node.id) || contains(node.name) || contains(node.type) { return true }
        if contains(Schema.node(node.type)?.label) { return true }
        for key in ["shape", "text", "src"] {
            if case .value(let value)? = node.props[key], contains(value.string) { return true }
        }
        return false
    }

    static func rows(
        _ s: Scene, selection: String?, collapsed: Set<String> = [], filter: String = "", pinned: Bool = true
    ) -> [TLRow] {
        let kids = children(s)
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        var keep: Set<String>?
        if !q.isEmpty {
            let parents = parentsByID(s)
            var visible = Set<String>()
            for node in s.nodes where matches(node, normalized: q) {
                var current = node.id
                // A previously visited branch already includes all of its ancestors.
                while visible.insert(current).inserted, let parent = parents[current] {
                    current = parent
                }
            }
            keep = visible
        }
        var out: [TLRow] = []
        func addProps(_ n: Node, _ depth: Int) {
            guard n.id == selection, n.id != cameraId else { return }
            for k in n.props.keys.sorted() where n.props[k]!.keyCount > 0 {
                out.append(TLRow(node: n, prop: k, depth: depth + 1))
            }
        }
        if pinned {
            for n in pseudoNodes(s) where q.isEmpty || matches(n, normalized: q) {
                out.append(TLRow(node: n, prop: nil, depth: 0)); addProps(n, 0)
            }
        }
        var visited = Set<String>()
        func walk(_ parent: String, _ depth: Int) {
            for n in (kids[parent] ?? []).reversed() where visited.insert(n.id).inserted {
                if let keep, !keep.contains(n.id) { continue }
                out.append(TLRow(node: n, prop: nil, depth: depth))
                addProps(n, depth)
                if keep != nil || !collapsed.contains(n.id) { walk(n.id, depth + 1) }
            }
        }
        walk("", 0)
        return out
    }

    static func visualOrder(_ rows: [TLRow]) -> [String] {
        rows.filter { $0.prop == nil && !isPinned($0.node.id) }.map(\.node.id)
    }

    static func rangeSelect(order: [String], anchor: String?, to id: String) -> [String] {
        guard let j = order.firstIndex(of: id) else { return [id] }
        guard let a = anchor, let i = order.firstIndex(of: a) else { return [id] }
        return Array(order[min(i, j)...max(i, j)])
    }

    enum Drop: Equatable { case above(String), below(String), into(String) }

    static func dropZone(
        _ s: Scene, rows: [TLRow], y: CGFloat, rowH: CGFloat, collapsed: Set<String>, dragging: [String]
    ) -> Drop? {
        let layerRows = rows.filter { $0.prop == nil && !isPinned($0.node.id) }
        guard rowH > 0, let last = layerRows.last, !dragging.isEmpty else { return nil }
        let i = Int(floor(y / rowH))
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
        guard let tn = s.node(target) else { return [] }
        let childrenByParent = children(s)
        func orderedSubtree(_ id: String) -> [String] {
            subtree(s, id, childrenByParent: childrenByParent)
        }
        let block = roots.flatMap(orderedSubtree)
        guard !block.contains(target) else { return [] }
        let newParent: String?
        let first: JSONValue
        let head = block[0]
        switch drop {
        case .above(let t):
            newParent = parent(tn, in: s)
            let anchor = orderedSubtree(t).last ?? t
            first = ["op": "move", "id": .string(head), "after": .string(anchor)]
        case .below(let t):
            newParent = parent(tn, in: s)
            let anchor = orderedSubtree(t).first ?? t
            first = ["op": "move", "id": .string(head), "before": .string(anchor)]
        case .into(let g):
            newParent = g
            let anchor = orderedSubtree(g).last ?? g
            first = ["op": "move", "id": .string(head), "after": .string(anchor)]
        }
        var ops: [JSONValue] = []
        let reparent = roots.filter { s.node($0).flatMap { parent($0, in: s) } != newParent }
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
        let parents = Set(roots.map { s.node($0).flatMap { parent($0, in: s) } ?? "" })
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
        for g in groups {
            guard let gn = s.node(g), gn.type == "group" else { continue }
            let kids = s.nodes.filter { $0.parent == g }
            let p = parent(gn, in: s)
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

    static func pseudoNodes(_ s: Scene) -> [Node] {
        var cam = Node(id: cameraId, type: "camera")
        cam.name = "Camera"
        if let c = s.camera { cam.props["camera"] = c }
        var look = Node(id: lookId, type: "look")
        look.name = "Look"
        if let p = s.post { look.props["post"] = p }
        if let f = s.fog { look.props["fog"] = f }
        return [cam, look]
    }

    private static func first(_ p: Prop?) -> JSONValue? {
        switch p {
        case .value(let v)?: return v
        case .keys(let ks)?: return ks.first?.v
        default: return nil
        }
    }

    static func cameraSummary(_ s: Scene) -> String {
        guard let c = s.camera else { return "not set · 2D only" }
        if case .expr = c { return "expression" }
        let v = first(c)
        var parts: [String] = []
        if let f = v?["fov"]?.double { parts.append("fov \(fmt(f))") }
        parts.append(c.keyCount > 1 ? "moving" : "static")
        if v?["dof"]?.object != nil { parts.append("dof") }
        if v?["shake"] != nil { parts.append("shake") }
        return parts.joined(separator: " · ")
    }

    static func lookSummary(_ s: Scene) -> String {
        var parts: [String] = []
        if let p = first(s.post) {
            if let sat = p["saturation"]?.double {
                if sat == 0 { parts.append("B&W") } else if sat != 1 { parts.append("sat \(fmt(sat))") }
            }
            if let c = p["contrast"]?.double, c != 1 { parts.append("contrast") }
            if let e = p["exposure"]?.double, e != 0 { parts.append("exposure") }
            for (k, label) in [
                ("bloom", "bloom"), ("vignette", "vignette"), ("grain", "grain"), ("motionBlur", "motion blur"),
                ("fade", "fade"),
            ] {
                if let x = p[k], x != .bool(false), x != .number(0), x != .null { parts.append(label) }
            }
        }
        if s.fog != nil { parts.append("fog") }
        if s.post?.isAnimated == true || s.fog?.isAnimated == true { parts.append("◆") }
        return parts.isEmpty ? "no grade" : parts.joined(separator: " · ")
    }
}
