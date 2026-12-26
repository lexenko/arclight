import Foundation

public struct ValidationIssue: Equatable, CustomStringConvertible, Sendable {
    public var node: String?
    public var message: String
    public var isExpression = false
    public var description: String { node.map { "\($0): \(message)" } ?? message }
}

public enum Validator {
    public static func validate(_ scene: Scene, expr: ExprEngine? = nil) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if scene.duration <= 0 { issues.append(.init(node: nil, message: "duration must be > 0")) }
        issues += Schema.checkScene(scene).map { .init(node: nil, message: $0) }
        let positions = scene.nodes.indicesByID
        let cycles = parentCycles(scene.nodes, positions: positions)
        for (i, n) in scene.nodes.enumerated() {
            func bad(_ m: String, expression: Bool = false) {
                issues.append(.init(node: n.id, message: m, isExpression: expression))
            }
            if n.id.isEmpty { bad("empty id") }
            if positions[n.id] != i { bad("duplicate id") }
            guard Node.types.contains(n.type) else {
                bad(
                    "unknown type '\(n.type)' (expected \(Node.types.sorted().joined(separator: ", ")))"
                        + Schema.suggestion(n.type, Array(Node.types)))
                continue
            }
            if let p = n.parent {
                if positions[p] == nil { bad("parent '\(p)' does not exist") }
                if cycles.contains(i) { bad("parent cycle") }
            }
            if let s = n.start, let e = n.end, e <= s { bad("out must be after in") }
            Schema.check(n).forEach { bad($0) }

            switch n.type {
            case "text": if n.props["text"] == nil { bad("text layer needs 'text'") }
            case "image": if n.props["src"] == nil { bad("image layer needs 'src'") }
            case "symbol":
                if case .value(let v)? = n.props["symbol"], let sym = v.string, let msg = missingBuiltIn(sym) {
                    bad("symbol \(msg)")
                }
            case "repeater":
                if case .value(let v)? = n.props["items"], let items = v.array?.compactMap(\.object) {
                    for (k, item) in items.enumerated() {
                        if let sym = item["symbol"]?.string, let msg = missingBuiltIn(sym) {
                            bad("items[\(k)].symbol \(msg)")
                        }
                        if item["path"] != nil {
                            do { _ = try SVGPath.sprite(item) } catch { bad("items[\(k)]: \(error)") }
                        }
                    }
                }
                if case .value(let v)? = n.props["instance"], let o = v.object, let expr {
                    for (k, raw) in o {
                        guard case .expr(let src)? = try? Prop(json: raw) else { continue }
                        if let err = expr.compileError(src) {
                            bad("instance.\(k): \(err)", expression: true)
                            continue
                        }
                        if k != "color", expr.evalBatch(src, t: 0, T: 0, d: scene.duration, n: 8) == nil {
                            bad("instance.\(k): fails when evaluated for all instances", expression: true)
                        }
                    }
                }
            default: break
            }
            if let expr {
                for (k, p) in n.props {
                    if case .expr(let src) = p, let err = expr.compileError(src) {
                        bad("\(k): \(err)", expression: true)
                    }
                }
            }
        }
        return issues
    }

    /// Walk each parent chain once. Only the repeated suffix belongs to the cycle,
    /// so a child that leads into a loop still gets its own diagnostics in scene order.
    private static func parentCycles(_ nodes: [Node], positions: [String: Int]) -> Set<Int> {
        var visited = Set<Int>()
        var cycles = Set<Int>()
        var path: [Int] = []
        for i in nodes.indices where nodes[i].parent != nil && !visited.contains(i) {
            path.removeAll(keepingCapacity: true)
            var next: Int? = i
            while let index = next {
                guard visited.insert(index).inserted else {
                    if let start = path.firstIndex(of: index) { cycles.formUnion(path[start...]) }
                    break
                }
                path.append(index)
                next = nodes[index].parent.flatMap { positions[$0] }
            }
        }
        // Duplicate entries cannot be reached through the first-ID lookup. Validate
        // their own parent link as well, even though they already carry a duplicate issue.
        if positions.count != nodes.count {
            for (i, node) in nodes.enumerated() where positions[node.id] != i {
                var parent = node.parent
                for _ in nodes.indices {
                    guard let id = parent, let index = positions[id] else { break }
                    if id == node.id { cycles.insert(i); break }
                    parent = nodes[index].parent
                }
            }
        }
        return cycles
    }

    private static func missingBuiltIn(_ sym: String) -> String? {
        guard sym.hasPrefix("basic/") || sym.hasPrefix("chess/"), !Symbols.exists(sym) else { return nil }
        let pack = sym.split(separator: "/").first.map(String.init) ?? ""
        return
            "'\(sym)' not found — available: \(Symbols.all().filter { $0.pack == pack }.map(\.id).joined(separator: ", "))"
    }
}
