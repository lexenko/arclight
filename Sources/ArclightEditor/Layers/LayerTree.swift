import ArclightCore
import Foundation

struct TLRow: Identifiable {
    let node: Node
    let prop: String?
    let depth: Int
    var childCount = 0
    var lockedByParent = false
    var soloVisible = true
    var id: String { prop.map { "\(node.id).\($0)" } ?? node.id }
}

extension Node {
    var layerLocked: Bool { props["_locked"] == .value(true) }
}

/// Lock state for a single selection or hit test. Only explicit locks propagate.
/// Pinned rows themselves are read-only even when they have no backing Node.
struct LayerLocks {
    private var locked = Set<String>()

    init(_ scene: Scene) {
        var pending = scene.nodes.compactMap { $0.layerLocked ? $0.id : nil }
        guard !pending.isEmpty else { return }
        let hierarchy = NodeHierarchy(scene.nodes)
        // Like Scene.node, use the first occurrence of a duplicate ID for
        // both the direct lock and its parent. A cycle must terminate.
        pending.removeAll { hierarchy.node($0)?.layerLocked != true }
        while let id = pending.popLast() {
            guard locked.insert(id).inserted else { continue }
            for child in hierarchy.children(of: id) where hierarchy.node(child.id)?.parent == id {
                pending.append(child.id)
            }
        }
    }

    func contains(_ id: String) -> Bool { LayerTree.isPinned(id) || locked.contains(id) }
}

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
        NodeHierarchy(scene.nodes).subtreeInDrawOrder(id)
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
        _ s: Scene, selection: String?, collapsed: Set<String> = [], filter: String = "", pinned: Bool = true,
        soloIds: Set<String> = []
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
        // Pop in reverse draw order. Explicit work items also cover deeply
        // nested imported layers without consuming the thread stack.
        var pending = (kids[""] ?? []).map { ($0, 0, false, soloIds.isEmpty) }
        while let (node, depth, inheritedLock, parentVisible) = pending.popLast() {
            guard visited.insert(node.id).inserted else { continue }
            if let keep, !keep.contains(node.id) { continue }
            let children = kids[node.id] ?? []
            let visible = parentVisible || soloIds.contains(node.id)
            out.append(
                TLRow(
                    node: node, prop: nil, depth: depth, childCount: children.count,
                    lockedByParent: inheritedLock, soloVisible: visible))
            addProps(node, depth)
            if keep != nil || !collapsed.contains(node.id) {
                let locked = inheritedLock || node.layerLocked
                for child in children { pending.append((child, depth + 1, locked, visible)) }
            }
        }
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
