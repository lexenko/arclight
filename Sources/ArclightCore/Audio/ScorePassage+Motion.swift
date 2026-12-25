import Foundation

extension ScorePassage {
    /// Authored reversals locate candidates. Parenting, easing, masks and camera motion
    /// can move the perceptual beat, so always compare these with rendered frames.
    struct Turns {
        let layer: String
        let property: String
        let times: [Double]

        var summary: String {
            let labels = times.suffix(5).map { String(format: "%.2f", $0) }
            return "\(layer.prefix(40)).\(property) " + labels.joined(separator: "/")
        }
    }

    static func turns(_ scene: Scene, fps: Double) -> [Turns] {
        let byID = Dictionary(scene.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = [Turns]()
        for node in scene.nodes {
            let start = node.start ?? 0
            var low = max(0, start), high = min(scene.duration, node.end ?? scene.duration)
            var ancestor: Node? = node
            var depth = 0
            while let current = ancestor {
                if current.props["step"] != nil || depth > 64 { high = low; break }
                low = max(low, current.start ?? 0)
                high = min(high, current.end ?? scene.duration)
                ancestor = current.parent.flatMap { byID[$0] }
                depth += 1
            }
            guard high > low else { continue }
            for (property, minimum) in [("scale", 0.08), ("x", 24.0), ("y", 24.0), ("rotation", 12.0)] {
                guard case .keys(let keys)? = node.props[property], keys.count >= 4 else { continue }
                var times: [Double] = []
                for i in 1..<(keys.count - 1) {
                    let t = start + keys[i].t
                    guard t >= low + 1 / fps, t < high - 1 / fps,
                        keys[i - 1].t < keys[i].t, keys[i].t < keys[i + 1].t,
                        let a = keys[i - 1].v.double, let b = keys[i].v.double, let c = keys[i + 1].v.double,
                        (b - a) * (c - b) < 0, min(abs(b - a), abs(c - b)) >= minimum
                    else { continue }
                    times.append(t)
                }
                if times.count >= 2 {
                    result.append(Turns(layer: node.id, property: property, times: times))
                }
            }
        }
        return result.sorted { ($0.times.last ?? 0) > ($1.times.last ?? 0) }
    }
}
