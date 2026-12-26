import Foundation

extension SceneOps {
    /// Compile a scale and values into ordinary, independently editable keys.
    /// The caller supplies styled rectangles and text, their row positions and in-points.
    static func setBars(_ fields: [String: JSONValue], in scene: inout Scene) throws -> [String] {
        let raw = JSONValue.object(fields)
        try LayoutAudit.BarScale.checkFields(raw, editing: true)
        let scale = try raw.decoded(as: LayoutAudit.BarScale.self)
        try scale.validate(scene: scene, last: scene.duration)
        let grow = try fields["grow"]?.decoded(as: Double.self) ?? 0
        let gap = try fields["labelGap"]?.decoded(as: Double.self)
        guard grow >= 0, (gap ?? 0) >= 0 else { throw ModelError.invalid("grow and labelGap must be nonnegative") }
        let vertical = scale.vertical == true
        let axis = vertical ? "y" : "x"
        let dimension = vertical ? "height" : "width"
        let thickness = vertical ? "width" : "height"
        let direction = scale.end > scale.zero ? 1.0 : -1.0
        func simple(_ n: Node) -> Bool {
            n.parent == nil
                && ["scale", "rotation", "rotationX", "rotationY", "anchor", "3d", "mask"].allSatisfy {
                    n.props[$0] == nil
                }
        }
        func ramp(_ start: Double, _ finish: Double) -> Prop {
            guard grow > 0 else { return .value(.number(finish)) }
            // Matching easing and times on center and extent pin the origin during growth.
            return .keys([
                Keyframe(t: 0, v: .number(start)),
                Keyframe(t: grow, v: .number(finish), ease: Easing("inOutCubic")),
            ])
        }
        var changed = [String]()
        for row in scale.rows {
            let i = try index(scene, row.bar), j = try index(scene, row.label)
            let bar = scene.nodes[i], label = scene.nodes[j]
            guard simple(bar), (bar.props["shape"] ?? .value("rect")) == .value("rect"),
                bar.props[thickness]?.isAnimated != true, grow < (bar.end ?? scene.duration) - (bar.start ?? 0)
            else {
                throw ModelError.invalid(
                    "\(row.bar) needs an untransformed root rectangle, fixed thickness and time to settle")
            }
            guard label.props["runs"] == nil, label.props["text"]?.isAnimated != true, gap == nil || simple(label)
            else {
                throw ModelError.invalid("\(row.label) needs plain text and, for labelGap, no parent or transforms")
            }

            let length = scale.length(row)
            scene.nodes[i].props[dimension] = ramp(0, abs(length))
            scene.nodes[i].props[axis] = ramp(scale.zero, scale.zero + length / 2)
            if label.props["text"]?.json.string?.contains("{v}") == true {
                guard label.props["value"]?.isAnimated != true, label.props["thousands"] == nil else {
                    throw ModelError.invalid("\(row.label) needs a static value without digit grouping")
                }
                let format = (scale.prefix ?? "") + "{v}" + (scale.suffix ?? "")
                scene.nodes[j].props["text"] = .value(.string(format))
                scene.nodes[j].props["value"] = .value(.number(row.value))
                scene.nodes[j].props["decimals"] = .value(.number(Double(scale.decimals)))
            } else {
                scene.nodes[j].props["text"] = .value(.string(scale.display(row)))
            }
            if let gap {
                scene.nodes[j].props[axis] = .value(.number(scale.zero + length + direction * gap))
                let align = vertical ? (direction > 0 ? "top" : "bottom") : (direction > 0 ? "left" : "right")
                scene.nodes[j].props[vertical ? "valign" : "align"] = .value(.string(align))
            }
            changed += [row.bar, row.label]
        }
        return changed
    }
}
