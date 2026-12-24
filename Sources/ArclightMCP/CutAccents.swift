import ArclightCore
import Foundation

extension MCPServer {
    /// Two places where sampling the cut once a second misses the action:
    /// adjacent fast gestures and a panel opening just before its copy.
    /// Point to a listen window. Never require sound on every transition.
    static func accentNotes(_ scene: Scene, stems: [SceneMix.Stem]) -> [String] {
        let music = stems.filter { $0.ref.role == "music" }
        let effects = stems.filter { !$0.isReference && ($0.ref.role ?? "sfx") == "sfx" }
        guard !music.isEmpty, !effects.isEmpty else { return [] }
        struct Move {
            let id: String
            let start: Double
            let end: Double
            let opens: Bool
        }
        var moves = [Move]()
        for n in scene.nodes where n.type != "text" {
            let t = n.start ?? 0
            for key in ["scale", "width", "height", "trim", "x", "y"] {
                guard case .keys(let keys) = n.props[key], let first = keys.first, let last = keys.last,
                    first.t >= 0, (0.12...1.2).contains(last.t - first.t), first.v != last.v,
                    t + last.t <= min(n.end ?? scene.duration, scene.duration) + 0.001
                else { continue }
                let opens = ["scale", "width", "height"].contains(key)
                if key == "x" || key == "y" {
                    guard abs((last.v.double ?? 0) - (first.v.double ?? 0)) >= 32 else { continue }
                }
                moves.append(Move(id: n.id, start: t + first.t, end: t + last.t, opens: opens))
                break
            }
        }
        moves.sort { $0.start < $1.start }
        let copy = scene.nodes.filter { $0.type == "text" && $0.props["reveal"] == nil }
            .map { $0.start ?? 0 }.sorted()
        func audible(_ stem: SceneMix.Stem, _ start: Double, _ end: Double) -> Bool {
            let lo = max(0, Int(start * Stereo.rate) - stem.start)
            let hi = min(stem.audio.count, Int(end * Stereo.rate) - stem.start)
            guard lo < hi else { return false }
            return (lo..<hi).contains { abs(stem.audio.l[$0]) > 0.001 || abs(stem.audio.r[$0]) > 0.001 }
        }
        var notes = [String]()
        var copyIndex = 0
        var coveredUntil = -1.0
        for (index, m) in moves.enumerated() {
            guard m.start > coveredUntil else { continue }
            while copyIndex < copy.count && copy[copyIndex] < m.start - 0.05 { copyIndex += 1 }
            let panel = m.opens && copyIndex < copy.count && copy[copyIndex] <= m.end + 0.15
            let next = moves.indices.contains(index + 1) ? moves[index + 1] : nil
            let pair = next.map { (0.06...0.38).contains($0.start - m.start) && $0.start < m.end + 0.1 } ?? false
            guard panel || pair else { continue }
            let end = pair ? max(m.end, next?.end ?? m.end) : m.end
            guard music.contains(where: { audible($0, m.start, end) }),
                !effects.contains(where: { audible($0, m.start - 0.12, end + 0.15) })
            else { continue }
            coveredUntil = end
            let ids = pair ? [m.id, next?.id].compactMap { $0 }.joined(separator: ", ") : m.id
            notes.append(
                "\(ids) at \(Format.number(m.start))–\(Format.number(end))s: music without local effects during \(panel ? "a size change with new copy" : "successive moves"). Does the track articulate the change? Try an accent against the score alone if it needs one."
            )
            if notes.count == 3 { break }
        }
        return notes
    }
}
