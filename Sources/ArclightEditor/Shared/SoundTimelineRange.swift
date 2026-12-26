import ArclightCore
import Foundation

/// A passage uses half-open frame bounds. Keep them together so observers
/// cannot see a new start frame with the old end frame or rate.
struct SoundTimelineRange: Equatable, Hashable, Sendable {
    let startFrame: Int
    let endFrameExclusive: Int
    let fps: Double

    init(startFrame: Int, endFrameExclusive: Int, fps: Double) {
        self.startFrame = min(Int.max - 1, max(0, startFrame))
        self.endFrameExclusive = max(self.startFrame + 1, endFrameExclusive)
        self.fps = SoundFrameGrid.rate(fps)
    }

    var startSeconds: Double { Double(startFrame) / fps }
    var endSeconds: Double { Double(endFrameExclusive) / fps }
    var durationSeconds: Double { endSeconds - startSeconds }
    var closedRange: ClosedRange<Double> { startSeconds...endSeconds }

    static func enclosing(_ clip: AudioClip, fps: Double, duration: Double) -> Self {
        SoundFrameGrid(duration: duration, fps: fps).enclosing(clip.audibleStart, clip.audibleEnd)
    }

    /// Compare the actual half-open sample bounds, including the final partial frame.
    func containsClip(_ clip: AudioClip, duration: Double) -> Bool {
        contains(start: clip.audibleStart, end: clip.audibleEnd, duration: duration)
    }

    func contains(start: Double, end: Double, duration: Double) -> Bool {
        let grid = SoundFrameGrid(duration: duration, fps: fps)
        let upper = endFrameExclusive >= grid.frameCount ? duration : endSeconds
        return start >= startSeconds && end <= upper
    }
}

/// Editor marks snap to the nearest frame. Clip selection rounds outward.
/// The joined export clock is different and rounds up at each scene cut.
struct SoundFrameGrid {
    let fps: Double
    let frameCount: Int

    init(duration: Double, fps: Double) {
        let rate = Self.rate(fps)
        self.fps = rate
        frameCount = max(1, Int(exactly: (duration * rate).rounded()) ?? 1)
    }

    fileprivate static func rate(_ fps: Double) -> Double { fps > 0 && fps.isFinite ? fps : 30 }

    func frame(at seconds: Double, rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Int {
        let value = (seconds * fps).rounded(rounding)
        guard value > 0 else { return 0 }
        return min(frameCount, Int(exactly: value) ?? frameCount)
    }

    func length(seconds: Double) -> Int { max(1, frame(at: seconds)) }

    var whole: SoundTimelineRange { range(0, frameCount) }

    func range(_ start: Int, _ endExclusive: Int) -> SoundTimelineRange {
        SoundTimelineRange(
            startFrame: min(max(0, start), frameCount - 1),
            endFrameExclusive: min(endExclusive, frameCount), fps: fps)
    }

    func enclosing(_ start: Double, _ end: Double) -> SoundTimelineRange {
        range(frame(at: start, rounding: .down), frame(at: end, rounding: .up))
    }

    func marking(start: Bool, at time: Double, current: SoundTimelineRange?) -> SoundTimelineRange {
        let cursor = frame(at: time)
        let second = length(seconds: 1)
        if start {
            let lo = min(cursor, frameCount - 1)
            let hi = current?.endFrameExclusive ?? frameCount
            return range(lo, hi <= lo ? lo + min(second, frameCount - lo) : hi)
        }
        let hi = max(1, cursor)
        let lo = current?.startFrame ?? 0
        return range(lo >= hi ? hi - second : lo, hi)
    }
}
