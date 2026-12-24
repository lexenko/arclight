import Foundation
import simd

/// A short last word can be a deliberate reveal. Return candidates for
/// inspection, never reflow authored text or move timings on read.
package enum LineBreakReview {
    package static func candidates(_ scene: Scene, project: Project) -> [String] {
        let ev = Evaluator(theme: scene.theme(over: project.theme))
        ev.variant = project.activeVariant
        ev.fps = scene.fps ?? project.fps
        var result = [String]()
        let text = scene.nodes.filter { $0.type == "text" }.prefix(160)
        for n in text {
            guard result.count < 3 else { break }
            guard let raw = n.props["text"]?.json.string, raw.count <= 2048 else { continue }
            if raw.contains("\n") || n.props["maxWidth"] != nil {
                let layoutNode = EvalNode(
                    node: n, world: matrix_identity_float4x4, opacity: 1, t: 0,
                    props: n.props.mapValues { ev.value($0, t: 0, T: n.start ?? 0, duration: scene.duration) })
                let layout = TextLayoutInput(layoutNode, evaluator: ev).layout()
                if let last = layout.glyphs.last?.line, last > 0 {
                    let tail = layout.glyphs.filter { $0.line == last }
                    let prior = layout.glyphs.filter { $0.line == last - 1 }
                    if tail.count <= 8, Set(tail.map(\.word)).count == 1, prior.count > tail.count * 2 {
                        result.append(n.id)
                        continue
                    }
                }
            }
            let words = raw.split(whereSeparator: \.isWhitespace)
            guard words.count == 1, raw.count <= 9, let y = n.props["y"]?.json.double,
                let size = n.props["size"]?.json.double, size > 0
            else { continue }
            let x = n.props["x"]?.json.double ?? 0
            if text.contains(where: { prev in
                guard prev.parent == n.parent, prev.id != n.id,
                    prev.props["font"] == n.props["font"], prev.props["size"] == n.props["size"],
                    let higher = prev.props["y"]?.json.double, (0.7...2.2).contains((y - higher) / size),
                    abs((prev.props["x"]?.json.double ?? 0) - x) < size,
                    let line = prev.props["text"]?.json.string, line.count >= max(9, 2 * raw.count),
                    line.split(whereSeparator: \.isWhitespace).count > 1,
                    (prev.start ?? 0) <= (n.start ?? 0),
                    abs((prev.end ?? scene.duration) - (n.end ?? scene.duration)) < 0.12
                else { return false }
                return true
            }) {
                result.append(n.id)
            }
        }
        return result
    }
}
