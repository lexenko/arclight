import ArclightPrompts
import Foundation

/// A timed edit of bundled recordings. The result remains a single movable clip.
package enum GestureEdit {
    package static func contacts(_ node: Node, in scene: Scene, project: Project) -> [Double] {
        let ev = Evaluator(theme: scene.theme(over: project.theme))
        ev.variant = project.activeVariant
        ev.fps = scene.fps ?? project.fps
        let start = node.start ?? 0
        guard node.type == "text", node.props["text"]?.isAnimated != true,
            let n = ev.evaluate(scene, T: start).first(where: { $0.node.id == node.id }),
            let r = n.props["reveal"]?.object, (r["by"]?.string ?? "char") == "char",
            (r["order"]?.string ?? "forward") == "forward"
        else { return [] }
        let count = TextLayoutInput(n, evaluator: ev).layout().unitCount["char"] ?? 0
        let stagger = r["stagger"]?.double ?? 0.03
        let delay = r["delay"]?.double ?? 0
        let end = min(node.end ?? scene.duration, scene.duration)
        guard stagger > 0, count <= 512 else { return [] }
        return (0..<count).compactMap { i in
            let t = start + delay + Double(i) * stagger
            let frame = (t * ev.fps + 1e-8).rounded(.down) + 1
            let contact = frame / ev.fps
            return contact >= max(0, start) && contact < end ? contact : nil
        }
    }

    /// Use the visible steps of a caret or wipe when a separate layer
    /// controls the timing. The first position is the resting pose.
    package static func cursorContacts(_ node: Node, in scene: Scene, project: Project) -> [Double] {
        let fps = scene.fps ?? project.fps
        let start = node.start ?? 0
        let end = min(scene.duration, node.end ?? scene.duration)
        guard case .keys(let keys) = node.props["x"], keys.count > 1, keys.count <= 513 else { return [] }
        var lastFrame: Double?
        return zip(keys, keys.dropFirst()).compactMap { before, key in
            guard let x = before.v.double, let next = key.v.double, x != next else { return nil }
            let frame = ceil((start + key.t) * fps - 1e-8) / fps
            guard frame >= max(0, start), frame < end, frame != lastFrame else { return nil }
            lastFrame = frame
            return frame
        }
    }

    package static func keys(_ times: [Double]) throws -> Stereo {
        guard times.count <= 512, let first = times.first, let last = times.last, first >= 0,
            last - first <= 30, times.allSatisfy(\.isFinite), times == times.sorted()
        else { throw ModelError.invalid("Use 1–512 sorted key times over up to 30 seconds.") }
        let bank = try Stereo.read(GestureRecording.keys.asset)
        // Eight 100ms edits, alternating key down and key up, from four different presses.
        let size = Int(Stereo.rate / 10)
        guard bank.count == size * 8 else { throw ModelError.invalid("Incomplete key recording") }
        var edit = Stereo(count: Int(((last - first) * Stereo.rate).rounded()) + size)
        var prior = -size, index = 0
        for t in times {
            let start = Int(((t - first) * Stereo.rate).rounded())
            if start - prior < size / 3 { continue }
            let tight = start - prior < size
            let take = (index * 3 + (index / 4) * 2) % 8
            let source = take * size
            let gain: Float = tight ? 0.64 : 0.95
            for i in 0..<size {
                edit.l[start + i] += bank.l[source + i] * gain
                edit.r[start + i] += bank.r[source + i] * gain
            }
            prior = start
            index += 1
        }
        return edit
    }

    package static func trace(_ duration: Double) throws -> Stereo {
        guard (0.1...15).contains(duration) else { throw ModelError.invalid("Trace duration must be 0.1–15s.") }
        let source = try Stereo.read(GestureRecording.trace.asset)
        let overlap = Int(0.15 * Stereo.rate)
        guard source.count > 2 * overlap else { throw ModelError.invalid("Incomplete trace recording") }
        let n = Int((duration * Stereo.rate).rounded())
        var edit = Stereo(count: n)
        let fade = min(n / 4, overlap)
        for start in stride(from: 0, to: n, by: source.count - overlap) {
            for i in 0..<min(source.count, n - start) {
                let j = start + i
                let head = start == 0 ? 1 : min(1, Float(i) / Float(overlap))
                let tail = min(1, Float(source.count - i) / Float(overlap))
                let gain = head * tail * Float(min(fade, j, n - 1 - j)) / Float(fade)
                edit.l[j] += source.l[i] * gain
                edit.r[j] += source.r[i] * gain
            }
        }
        return edit
    }
}
