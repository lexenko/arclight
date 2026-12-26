import Foundation

/// A geometry-only edit of an existing scene. The project canvas, timeline,
/// sounds, parentage and layer order remain untouched. Save only after preflight.
package enum SceneRefit {
    package struct Placement: Decodable {
        let id: String
        let x: Double?
        let y: Double?
        let scaleBy: Double?
        let width: Double?
        let height: Double?
        let align: String?
        let fit: CopyFit?
        let contain: [Double]?
    }

    package struct Proposal {
        package let scene: Scene
        package let changed: [String]
        package let fits: [String]
    }

    package static func propose(
        scene: Scene, project: Project, size: [Int]?, layers: [Placement], assets: URL? = nil
    ) throws -> Proposal {
        guard size != nil || !layers.isEmpty, layers.count <= 256 else {
            throw ModelError.invalid("Specify a new scene size or up to 256 placements")
        }
        var copy = scene
        if let size {
            guard size.count == 2, size.allSatisfy({ (16...SafeNumber.maxCanvas).contains($0) }) else {
                throw ModelError.invalid("size requires two dimensions in 16…\(SafeNumber.maxCanvas)")
            }
            copy.size = size
        }
        let evaluator = Evaluator(theme: scene.theme(over: project.theme))
        evaluator.variant = project.activeVariant
        var ids = Set<String>()
        var plans = [(index: Int, spec: CopyFit, result: CopyFit.Candidate)]()
        var sharedSizes = [String: Int]()
        var slots = [(index: Int, box: CGRect)]()
        for p in layers {
            guard ids.insert(p.id).inserted, let i = copy.nodes.firstIndex(where: { $0.id == p.id }) else {
                throw ModelError.invalid("Unknown or repeated layer '\(p.id)'")
            }
            var node = copy.nodes[i]
            if let rect = p.contain {
                let (w, h) = project.size(for: copy)
                guard node.parent == nil, ["group", "shape", "image", "symbol"].contains(node.type),
                    p.x == nil, p.y == nil, p.width == nil, p.height == nil, p.scaleBy == nil, p.fit == nil,
                    p.align == nil,
                    rect.count == 4, rect[0] >= 0, rect[1] >= 0, rect[2] > 0, rect[3] > 0,
                    rect[0] + rect[2] <= Double(w), rect[1] + rect[3] <= Double(h)
                else {
                    throw ModelError.invalid(
                        "\(p.id) needs contain:[left,top,width,height] inside the canvas, alone on root artwork")
                }
                slots.append((i, CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3])))
                continue
            }
            for (field, target) in [("x", p.x), ("y", p.y), ("width", p.width), ("height", p.height)] {
                guard let target else { continue }
                if field == "width" || field == "height" {
                    let resizable =
                        node.type == "image"
                        || (node.type == "shape"
                            && ["rect", "ellipse"].contains(node.props["shape"]?.json.string ?? "rect"))
                    guard resizable, target > 0, target.isFinite,
                        node.props[field]?.isAnimated != true
                    else { throw ModelError.invalid("\(p.id).\(field) needs a static shape or image dimension") }
                    node.props[field] = .value(.number(target))
                } else {
                    node.props[field] = try transform(node.props[field] ?? .value(0), id: p.id, field: field) {
                        value, start in value + (target - start)
                    }
                }
            }
            if let factor = p.scaleBy {
                _ = try SafeNumber.positive(factor, "scaleBy", max: SafeNumber.maxScale)
                node.props["scale"] = try transform(node.props["scale"] ?? .value(1), id: p.id, field: "scale") {
                    value, _ in value * factor
                }
            }
            if let align = p.align {
                guard node.type == "text", ["left", "center", "right"].contains(align),
                    node.props["align"]?.isAnimated != true
                else { throw ModelError.invalid("\(p.id) needs static text alignment left, center or right") }
                node.props["align"] = .value(.string(align))
            }
            if let fit = p.fit {
                let result = try fit.measure(node, evaluator: evaluator)
                if let group = fit.shared {
                    sharedSizes[group] = min(result.size, sharedSizes[group] ?? result.size)
                }
                plans.append((i, fit, result))
            }
            copy.nodes[i] = node
        }
        // Measure first. Only the tightest slot decides a recurring style's size.
        // Re-wrap at the shared size since the best line breaks may have changed.
        var fits = [String]()
        for (i, spec, measured) in plans {
            var fit = measured
            if let group = spec.shared, let size = sharedSizes[group], size != measured.size {
                fit = try spec.measure(copy.nodes[i], evaluator: evaluator, at: size)
            }
            if let text = spec.text { copy.nodes[i].props["text"] = .value(.string(text)) }
            copy.nodes[i].props["size"] = .value(.number(Double(fit.size)))
            copy.nodes[i].props["maxWidth"] = .value(.number(fit.width))
            fits.append(
                "\(copy.nodes[i].id) \(fit.size)px, \(fit.lines) lines within \(SafeNumber.describe(fit.width))px")
        }
        if !slots.isEmpty {
            fits += try contain(slots, in: &copy, project: project, assets: assets)
        }
        let changed = zip(scene.nodes, copy.nodes).compactMap { $0 == $1 ? nil : $1.id }
        return Proposal(scene: copy, changed: changed, fits: fits)
    }

    /// One uniform map in screen space for the whole motion envelope. A root
    /// transform lets us apply it to every pose by editing only three curves.
    private static func contain(
        _ slots: [(index: Int, box: CGRect)], in scene: inout Scene, project: Project, assets: URL?
    ) throws -> [String] {
        var options = LayoutAudit.Options()
        options.allLayers = true
        let scan = try LayoutAudit(scene: scene, project: project, options: options, assets: assets)
        guard scan.limits.isEmpty else {
            throw ModelError.invalid(
                "Cannot measure artwork for contain. " + scan.limits.sorted().prefix(4).joined(separator: "\n"))
        }
        let children = Dictionary(grouping: scene.nodes, by: \.parent)
        var results = [String]()
        for (i, slot) in slots {
            let id = scene.nodes[i].id
            var extent = CGRect.null
            var pending = [id]
            while let item = pending.popLast() {
                if let box = scan.bounds[item] { extent = extent.union(box) }
                pending += (children[item] ?? []).map(\.id)
            }
            guard !extent.isEmpty else { throw ModelError.invalid("No visible artwork in \(id)") }
            let factor = try SafeNumber.positive(
                min(slot.width / extent.width, slot.height / extent.height),
                "contain scale for \(id)", max: SafeNumber.maxScale)
            var props = scene.nodes[i].props
            for (axis, source, target) in [("x", extent.midX, slot.midX), ("y", extent.midY, slot.midY)] {
                props[axis] = try transform(props[axis] ?? .value(0), id: id, field: axis) { value, _ in
                    target + (value - source) * factor
                }
            }
            props["scale"] = try transform(props["scale"] ?? .value(1), id: id, field: "scale") { value, _ in
                value * factor
            }
            scene.nodes[i].props = props
            results.append("\(id) motion fitted at \(LayoutAudit.px(100 * factor))%")
        }
        return results
    }

    /// Position is the new value of the first key. Translate the entire curve,
    /// including overshoot, rather than flattening it to a constant.
    private static func transform(
        _ prop: Prop, id: String, field: String, map: (Double, Double) -> Double
    ) throws -> Prop {
        let invalid = ModelError.invalid(
            "\(id).\(field) needs numeric values or keys. Preserve expressions and tokens manually.")
        func number(_ v: JSONValue, _ first: JSONValue) throws -> JSONValue {
            guard case .number(let a) = v, case .number(let b) = first else { throw invalid }
            let result = map(a, b)
            guard result.isFinite else { throw invalid }
            return .number(result)
        }
        func adjust(_ v: JSONValue, _ first: JSONValue) throws -> JSONValue {
            if field == "scale", let pair = v.array, pair.count == 2 {
                return .array(try pair.map { try number($0, $0) })
            }
            return try number(v, field == "scale" ? v : first)
        }
        switch prop {
        case .value(let v): return try .value(adjust(v, v))
        case .keys(let keys):
            guard let first = keys.first else { throw invalid }
            return try .keys(
                keys.map { key in
                    var next = key
                    next.v = try adjust(key.v, first.v)
                    return next
                })
        case .expr: throw invalid
        }
    }
}
