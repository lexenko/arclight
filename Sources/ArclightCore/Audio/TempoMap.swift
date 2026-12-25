import Foundation

/// Exact analytic mapping between beats and seconds for a constant tempo or a linear
/// accelerando/ritardando (`linearBPM`). Also fits an accelerating roll of counted events.
public struct TempoMap: Equatable, Sendable {
    public enum Shape: String, Sendable {
        case constant
        case linearBPM
    }

    public let shape: Shape
    public let start: Double
    public let end: Double
    public let beats: Double
    public let startBPM: Double
    public let endBPM: Double

    /// - Parameters:
    ///   - start: Absolute scene second of beat 0.
    ///   - end: Absolute scene second of the final beat, or nil to derive from `beats`.
    ///   - beats: Total beats in the span, or nil to derive from `end`.
    ///   - shape: `.constant` (one BPM) or `.linearBPM` (two endpoint BPMs).
    ///   - bpm: One BPM for constant tempo, or [startBPM, endBPM] for `linearBPM`.
    public init(
        start: Double = 0, end: Double? = nil, beats: Double? = nil, shape: Shape = .constant, bpm: [Double]
    ) throws {
        guard start.isFinite, start >= 0 else {
            throw ModelError.invalid("TempoMap start must be a non-negative scene second.")
        }
        guard !bpm.isEmpty, bpm.count <= 2, bpm.allSatisfy({ $0.isFinite && (20...480).contains($0) }) else {
            throw ModelError.invalid("TempoMap bpm needs 1–2 values between 20 and 480 BPM.")
        }
        let b0 = bpm[0]
        let b1: Double
        switch shape {
        case .constant:
            guard bpm.count == 1 || abs(bpm[1] - b0) < 1e-9 else {
                throw ModelError.invalid("Constant tempo accepts one BPM; use shape linearBPM for a ramp.")
            }
            b1 = b0
        case .linearBPM:
            guard bpm.count == 2 else {
                throw ModelError.invalid("linearBPM needs [startBPM, endBPM].")
            }
            b1 = bpm[1]
        }
        guard let end, let beats else {
            if let end {
                let span = end - start
                guard end.isFinite, span > 0 else {
                    throw ModelError.invalid("TempoMap end must be after start.")
                }
                let total = (b0 + b1) / 2 * span / 60
                guard total > 0 else { throw ModelError.invalid("TempoMap span has no beats.") }
                self.init(unchecked: shape, start: start, end: end, beats: total, b0: b0, b1: b1)
                return
            }
            if let beats {
                guard beats.isFinite, beats > 0 else {
                    throw ModelError.invalid("TempoMap beats must be positive.")
                }
                let span = beats * 120 / (b0 + b1)
                self.init(unchecked: shape, start: start, end: start + span, beats: beats, b0: b0, b1: b1)
                return
            }
            throw ModelError.invalid("Clock needs at least two of to (end second) and beats.")
        }
        guard end.isFinite, end > start else {
            throw ModelError.invalid("TempoMap end must be after start.")
        }
        guard beats.isFinite, beats > 0 else {
            throw ModelError.invalid("TempoMap beats must be positive.")
        }
        let span = end - start
        let derived = (b0 + b1) / 2 * span / 60
        guard abs(derived - beats) <= max(0.01, beats * 0.0005) else {
            throw ModelError.invalid(
                "Conflicting clock endpoints: \(Format.number(span))s at \(Format.number(b0))→\(Format.number(b1)) BPM is \(Format.number(derived.rounded(places: 3))) beats, not \(Format.number(beats))."
            )
        }
        self.init(unchecked: shape, start: start, end: end, beats: beats, b0: b0, b1: b1)
    }

    private init(unchecked shape: Shape, start: Double, end: Double, beats: Double, b0: Double, b1: Double) {
        self.shape = shape
        self.start = start
        self.end = end
        self.beats = beats
        self.startBPM = b0
        self.endBPM = b1
    }

    public static func constant(start: Double = 0, bpm: Double) throws -> TempoMap {
        try TempoMap(start: start, beats: 60, shape: .constant, bpm: [bpm])
    }

    public var span: Double { end - start }

    /// Linear tempo slope in BPM per second.
    private var slope: Double { (endBPM - startBPM) / span }

    /// Absolute scene second for a beat position (beats may extend before/after the span).
    public func time(forBeat beat: Double) -> Double {
        guard beat.isFinite else { return start }
        if beat <= 0 { return start + beat * 60 / startBPM }
        if beat >= beats { return end + (beat - beats) * 60 / endBPM }
        let k = slope
        if abs(k) < 1e-12 { return start + 60 * beat / startBPM }
        let disc = max(0, startBPM * startBPM + 120 * k * beat)
        let relative = 120 * beat / (startBPM + disc.squareRoot())
        return start + relative
    }

    /// Beat position for an absolute scene second (seconds outside the span extrapolate at endpoint BPM).
    public func beat(forTime time: Double) -> Double {
        guard time.isFinite else { return 0 }
        if time <= start { return (time - start) * startBPM / 60 }
        if time >= end { return beats + (time - end) * endBPM / 60 }
        let t = time - start
        let k = slope
        return (startBPM * t + 0.5 * k * t * t) / 60
    }

    public func time(atBeat beat: Double) -> Double { time(forBeat: beat) }
    public func beat(atTime time: Double) -> Double { beat(forTime: time) }
    public func seconds(forBeat beat: Double) -> Double { time(forBeat: beat) }
    public func beats(forTime time: Double) -> Double { beat(forTime: time) }

    /// Instantaneous tempo at a beat, clamped to the declared span.
    public func bpm(atBeat beat: Double) -> Double {
        guard abs(slope) > 1e-12 else { return startBPM }
        let relative = min(max(beat, 0), beats)
        let seconds = time(forBeat: relative) - start
        return min(max(startBPM + slope * seconds, min(startBPM, endBPM)), max(startBPM, endBPM))
    }

    // MARK: - Counted roll gesture

    /// Fits `w_i = (1 - i/(n-1))^γ + floor` for the n = count-1 intervals of a roll so the
    /// first spacing is `firstSpacing`, the last is `lastSpacing`, and the sum spans the duration.
    public struct Roll: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let count: Int
        public let firstSpacing: Double
        public let lastSpacing: Double
        public let gamma: Double
        public let floor: Double
        public let intervals: [Double]
        public let times: [Double]

        public init(start: Double, end: Double, count: Int, firstSpacing: Double, lastSpacing: Double) throws {
            guard start.isFinite, end.isFinite, end > start else {
                throw ModelError.invalid("Roll needs an end after its start.")
            }
            guard (2...512).contains(count) else {
                throw ModelError.invalid("Roll count needs 2…512 events.")
            }
            guard firstSpacing.isFinite, lastSpacing.isFinite, firstSpacing > 0, lastSpacing > 0 else {
                throw ModelError.invalid("Roll spacing endpoints must be positive seconds.")
            }
            let total = end - start
            let n = count - 1
            let tolerance = max(0.0005, total * 0.005)
            if n == 1 {
                guard abs(total - firstSpacing) <= tolerance, abs(total - lastSpacing) <= tolerance else {
                    throw ModelError.invalid(
                        "Two roll events span \(Format.number(total))s; first/last spacing must equal that.")
                }
                self.start = start
                self.end = end
                self.count = count
                self.firstSpacing = firstSpacing
                self.lastSpacing = lastSpacing
                self.gamma = 0
                self.floor = 0
                self.intervals = [total]
                self.times = [start, end]
                return
            }
            if abs(firstSpacing - lastSpacing) <= firstSpacing * 1e-9 {
                let each = total / Double(n)
                guard abs(each - firstSpacing) <= tolerance else {
                    throw ModelError.invalid(
                        "Equal roll endpoints imply uniform \(Format.number(each.rounded(places: 4)))s spacing across \(n) intervals, not \(Format.number(firstSpacing))s."
                    )
                }
                self.start = start
                self.end = end
                self.count = count
                self.firstSpacing = firstSpacing
                self.lastSpacing = lastSpacing
                self.gamma = 0
                self.floor = 0
                self.intervals = [Double](repeating: each, count: n)
                self.times = (0...n).map { start + each * Double($0) }
                return
            }
            if firstSpacing > lastSpacing {
                let fit = try Self.fitAccelerating(
                    total: total, intervals: n, first: firstSpacing, last: lastSpacing, tolerance: tolerance)
                let times = Self.cumulative(start: start, intervals: fit.intervals, end: end)
                self.start = start
                self.end = end
                self.count = count
                self.firstSpacing = firstSpacing
                self.lastSpacing = lastSpacing
                self.gamma = fit.gamma
                self.floor = fit.floor
                self.intervals = fit.intervals
                self.times = times
            } else {
                // A ritardando roll is the reverse of an accelerating one whose endpoints swap.
                let fit = try Self.fitAccelerating(
                    total: total, intervals: n, first: lastSpacing, last: firstSpacing, tolerance: tolerance)
                let intervals = Array(fit.intervals.reversed())
                let times = Self.cumulative(start: start, intervals: intervals, end: end)
                self.start = start
                self.end = end
                self.count = count
                self.firstSpacing = firstSpacing
                self.lastSpacing = lastSpacing
                self.gamma = fit.gamma
                self.floor = fit.floor
                self.intervals = intervals
                self.times = times
            }
        }

        private struct Fit {
            var gamma: Double
            var floor: Double
            var intervals: [Double]
        }

        private static func weights(_ gamma: Double, _ floor: Double, _ intervals: Int) -> [Double] {
            (0..<intervals).map { i in
                pow(1 - Double(i) / Double(intervals - 1), gamma) + floor
            }
        }

        private static func fitAccelerating(
            total: Double, intervals n: Int, first: Double, last: Double, tolerance: Double
        ) throws -> Fit {
            let floor = last / (first - last)
            let w0 = 1 + floor
            let target = total * w0 / first
            let maxSum = Double(n) * w0
            let minSum = 1 + Double(n) * floor
            let minTotal = first * minSum / w0
            let maxTotal = Double(n) * first
            guard total <= maxTotal + tolerance else {
                throw ModelError.invalid(
                    "Roll conflict: \(n) intervals starting at \(Format.number(first))s exceed \(Format.number(total))s; shorten the span or reduce count."
                )
            }
            guard total >= minTotal - tolerance else {
                throw ModelError.invalid(
                    "Roll conflict: reaching \(Format.number(last))s from \(Format.number(first))s over \(n) intervals needs at least \(Format.number(minTotal.rounded(places: 3)))s."
                )
            }
            func sum(_ gamma: Double) -> Double { weights(gamma, floor, n).reduce(0, +) }
            var gamma = 0.0
            if target < maxSum - 1e-9 {
                var high = 1.0
                while high < 4096, sum(high) > target { high *= 2 }
                var low = 0.0
                for _ in 0..<80 {
                    let mid = (low + high) / 2
                    if sum(mid) > target { low = mid } else { high = mid }
                }
                gamma = (low + high) / 2
            }
            let w = weights(gamma, floor, n)
            let scale = total / w.reduce(0, +)
            let fitted = w.map { $0 * scale }
            return Fit(gamma: gamma, floor: floor, intervals: fitted)
        }

        private static func cumulative(start: Double, intervals: [Double], end: Double) -> [Double] {
            var times = [start]
            var running = start
            for interval in intervals.dropLast() {
                running += interval
                times.append(running)
            }
            times.append(end)
            return times
        }
    }

    /// Event times of a fitted roll, from `start` through `end` inclusive.
    public static func roll(
        start: Double, end: Double, count: Int, firstSpacing: Double, lastSpacing: Double
    ) throws -> [Double] {
        try Roll(start: start, end: end, count: count, firstSpacing: firstSpacing, lastSpacing: lastSpacing).times
    }
}
