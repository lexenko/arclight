import Foundation

extension DirectorReview {
    /// Keep both sides of a late transition in the sheet, even if the final frame is black.
    static func evidenceTimes(scene: Scene, fps: Double) -> [Double] {
        var times = sampleTimes(duration: scene.duration, fps: fps)
        guard fps.isFinite, fps >= 1, let last = times.last, last > 3.5 else { return times }
        let pad = max(0.1, 2 / fps)
        let earliest = max(3 + pad, scene.duration * 0.65)
        let latest = last - pad - 0.1
        guard earliest < latest else { return times }
        let range = earliest...latest
        let edges = scene.nodes.flatMap { [$0.start, $0.end].compactMap { $0 } }.filter(range.contains)
        // A group leaving as another arrives is stronger evidence than a marker alone.
        var votes: [Double: Int] = [:]
        for edge in edges { votes[(edge * fps).rounded(), default: 0] += 1 }
        for marker in scene.markers ?? [] where range.contains(marker.t) {
            votes[(marker.t * fps).rounded(), default: 0] += 2
        }
        guard let focus = votes.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else {
            // A continuous shot may have no markers. Retain a frame before its final fade.
            let t = ((last - min(0.65, scene.duration * 0.09)) * fps).rounded() / fps
            if t > 3, times.count < ContactSheet.maxFrames, times.allSatisfy({ abs($0 - t) >= 0.1 }) {
                times.append(t)
                times.sort()
            }
            // In an unmarked take a sound placement can locate an otherwise unseen gesture.
            // Prefer the cue furthest from existing samples. Placement is not proof of sync.
            let cues = scene.resolvedAudibleClips().compactMap { clip -> Double? in
                guard clip.ref.role == "sfx", let offset = clip.ref.offset, range.contains(offset) else { return nil }
                return (offset * fps).rounded() / fps
            }
            func distance(_ cue: Double) -> Double { times.map { abs($0 - cue) }.min() ?? 0 }
            if let cue = cues.max(by: { distance($0) < distance($1) }), distance(cue) >= 0.4 {
                if times.count >= ContactSheet.maxFrames, times.filter({ $0 <= 3 }).count >= 6 {
                    times.remove(at: 2)
                }
                if times.count < ContactSheet.maxFrames { times.append(cue) }
            }
            return times.sorted()
        }
        // A break and a quick return can tie. If a broad sample already shows
        // the return, bracket the preceding break so we see all three states.
        let latestBeat = focus.key / fps
        var beat = latestBeat
        if times.contains(where: { $0 >= latestBeat && $0 <= latestBeat + 0.25 }),
            let previous = votes.filter({ $0.value == focus.value && $0.key < focus.key }).keys.max()
        {
            let gap = latestBeat - previous / fps
            if gap >= 2 * pad && gap <= 0.65 { beat = previous / fps }
        }
        let center = min(latest, max(earliest, beat))
        let pair = [center - pad, center + pad].map { ($0 * fps).rounded() / fps }
        for t in pair where times.allSatisfy({ abs($0 - t) >= 0.05 }) {
            if times.count >= ContactSheet.maxFrames {
                // Retain the next broad sample too. A restart may only become visible there.
                guard times.prefix(6).allSatisfy({ $0 <= 3 }) else { continue }
                times.remove(at: 2)
            }
            times.append(t)
        }
        return times.sorted()
    }
}
