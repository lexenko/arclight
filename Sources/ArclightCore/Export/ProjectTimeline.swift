import Foundation

/// A cut belongs to the incoming scene. Round once per shot, exactly as a joined export does.
public struct ProjectTimeline: Sendable {
    public let fps: Double
    public let counts: [Int]
    public let starts: [Int]
    public let frames: Int
    public var duration: Double { Double(frames) / fps }

    public init(scenes: [Scene], fps: Double) {
        self.fps = fps
        counts = scenes.map { max(1, Int(($0.duration * fps).rounded(.up))) }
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
        return locate(frame: Int(min(duration, max(0, seconds)) * fps + 1e-8))
    }
}
