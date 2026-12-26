import Foundation

/// A cut belongs to the incoming scene. Round once per shot, exactly as a joined export does.
public struct ProjectTimeline: Sendable {
    public let fps: Double
    public let counts: [Int]
    public let starts: [Int]
    public let frames: Int
    public var duration: Double { Double(frames) / fps }

    public init(scenes: [Scene], fps: Double) {
        // Preview and review can receive an unvalidated project. Keep one
        // addressable frame for a malformed shot. Export validates the source
        // separately and reports the invalid value before it builds a timeline.
        let rate = fps.isFinite && fps > 0 ? fps : 30
        self.fps = rate
        counts = scenes.map { scene in
            guard let count = Int(exactly: (scene.duration * rate).rounded(.up)),
                (1...SafeNumber.maxCount).contains(count)
            else { return 1 }
            return count
        }
        var sum = 0
        starts = counts.map { n in
            defer { sum += n }; return sum
        }
        frames = sum
    }

    public func locate(frame: Int) -> (index: Int, local: Int)? {
        guard frames > 0 else { return nil }
        let f = min(max(frame, 0), frames - 1)
        var lo = 0, hi = starts.count
        while lo + 1 < hi {
            let middle = (lo + hi) / 2
            if starts[middle] <= f { lo = middle } else { hi = middle }
        }
        return (lo, f - starts[lo])
    }

    public func locate(seconds: Double) -> (index: Int, local: Int)? {
        guard seconds.isFinite else { return nil }
        let position = min(duration, max(0, seconds)) * fps + 1e-8
        return locate(frame: Int(exactly: position.rounded(.down)) ?? frames)
    }
}
