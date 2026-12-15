import Foundation

/// Only flag measurable differences. A deliberate cut is never a validation error.
public enum SceneContinuity {
    public static func hints(for scene: Scene, in store: ProjectStore) -> [String] {
        let scenes = store.orderedScenes
        guard let index = scenes.firstIndex(where: { $0.id == scene.id }) else { return [] }
        var cuts: [String] = []
        if index > 0 { cuts.append(compare(scenes[index - 1], scene, project: store.project)) }
        if index + 1 < scenes.count { cuts.append(compare(scene, scenes[index + 1], project: store.project)) }
        return cuts
    }

    static func compare(_ left: Scene, _ right: Scene, project: Project) -> String {
        let fps = left.fps ?? project.fps
        let end = max(0, (ceil(left.duration * fps) - 1) / max(1, fps))
        let a = project.size(for: left), b = project.size(for: right)
        var changes: [String] = []
        if a != b { changes.append("canvas size") }
        if fps != (right.fps ?? project.fps) { changes.append("frame rate") }
        if left.background != right.background { changes.append("background") }
        let shared = Set(left.nodes.map(\.id)).intersection(right.nodes.map(\.id))
        if !shared.isEmpty {
            func visible(_ scene: Scene, _ time: Double) -> [String: EvalNode] {
                let ev = Evaluator(theme: scene.theme(over: project.theme))
                ev.variant = project.activeVariant
                var result: [String: EvalNode] = [:]
                for node in ev.evaluate(scene, T: time)
                where shared.contains(node.node.id) && !node.is3D && node.opacity > 0.05 {
                    result[node.node.id] = node
                }
                return result
            }
            let before = visible(left, end), after = visible(right, 0)
            for id in before.keys.sorted() where changes.count < 5 {
                guard let l = before[id], let r = after[id], l.node.type == r.node.type else { continue }
                let p = l.world.columns.3, q = r.world.columns.3
                let dx = abs(p.x / Float(max(1, a.0)) - q.x / Float(max(1, b.0)))
                let dy = abs(p.y / Float(max(1, a.1)) - q.y / Float(max(1, b.1)))
                var fields: [String] = []
                if max(dx, dy) > 0.08 { fields.append("position") }
                for key in ["src", "font", "fill", "scale", "fontSize"] where l.props[key] != r.props[key] {
                    fields.append(key)
                }
                if !fields.isEmpty { changes.append("@\(id.prefix(40)) " + fields.joined(separator: "/")) }
            }
        }
        let cut = "\(left.id)@\(String(format: "%.3f", end))s → \(right.id)@0s"
        return "Cut review \(cut)"
            + (changes.isEmpty ? "" : " · check intentional changes in " + changes.joined(separator: ", "))
    }
}
