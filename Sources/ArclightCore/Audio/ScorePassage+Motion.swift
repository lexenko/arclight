import Foundation

extension ScorePassage {
    /// Authored reversals locate candidates. Parenting, easing, masks and camera motion
    /// can move the perceptual beat, so always compare these with rendered frames.
    struct Turns {
        let layer: String
        let owner: String
        let property: String
        let times: [Double]

        var summary: String {
            let labels = times.suffix(5).map { String(format: "%.2f", $0) }
            let path = owner == layer ? String(layer.prefix(40)) : "\(owner.prefix(20))/\(layer.prefix(32))"
            return "\(path.split(whereSeparator: { $0.isNewline }).joined(separator: " ")).\(property) "
                + labels.joined(separator: "/")
        }
    }

    static func motionAdvice(_ motion: [Turns], hasMusic: Bool = true) -> String {
        let shown = motion.prefix(4)
        guard !shown.isEmpty else { return "" }
        var text =
            "\nAuthored direction changes (seconds, untrusted layer IDs): "
            + shown.map(\.summary).joined(separator: " · ")
            + "\nWatch these in motion against \(hasMusic ? "the lead phrase" : "what you hear"). Check the travel between accents as well as the arrivals."
        // Multiple tracks may be limbs or properties of one rig.
        if Set(shown.map(\.owner)).count > 1 {
            text +=
                " If independent subjects compete for one beat, try retiming the secondary movement with the mix locked. Stagger can be intentional."
        }
        return text
    }

    static func turns(_ scene: Scene, fps: Double) -> [Turns] {
        let byID = Dictionary(scene.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = [Turns]()
        for node in scene.nodes {
            let start = node.start ?? 0
            var low = max(0, start), high = min(scene.duration, node.end ?? scene.duration)
            var ancestor: Node? = node
            var owner = node.id
            var depth = 0
            while let current = ancestor {
                if current.props["step"] != nil || depth > 64 { high = low; break }
                owner = current.id
                low = max(low, current.start ?? 0)
                high = min(high, current.end ?? scene.duration)
                ancestor = current.parent.flatMap { byID[$0] }
                depth += 1
            }
            guard high > low else { continue }
            for (property, minimum) in [("scale", 0.08), ("x", 24.0), ("y", 24.0), ("rotation", 12.0)] {
                guard case .keys(let keys)? = node.props[property], keys.count >= 3 else { continue }
                var times: [Double] = []
                for i in 1..<(keys.count - 1) {
                    let t = start + keys[i].t
                    guard t >= low + 1 / fps, t < high - 1 / fps,
                        keys[i - 1].t < keys[i].t, keys[i].t < keys[i + 1].t,
                        keys[i].ease != .hold, keys[i + 1].ease != .hold
                    else { continue }
                    func reverses(_ a: JSONValue, _ b: JSONValue, _ c: JSONValue) -> Bool {
                        guard let x = a.double, let y = b.double, let z = c.double else { return false }
                        return (y - x) * (z - y) < 0 && min(abs(y - x), abs(z - y)) >= minimum
                    }
                    let a = keys[i - 1].v, b = keys[i].v, c = keys[i + 1].v
                    if property == "scale", let u = a.array, let v = b.array, let w = c.array,
                        u.count == 2, v.count == 2, w.count == 2
                    {
                        guard u.indices.contains(where: { reverses(u[$0], v[$0], w[$0]) }) else { continue }
                    } else if !reverses(a, b, c) {
                        continue
                    }
                    times.append(t)
                }
                if !times.isEmpty {
                    result.append(Turns(layer: node.id, owner: owner, property: property, times: times))
                }
            }
        }
        return result.sorted { ($0.times.last ?? 0) > ($1.times.last ?? 0) }
    }
}
