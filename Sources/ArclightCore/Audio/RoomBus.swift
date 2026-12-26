import Foundation

/// Deterministic stereo room send bus combining decorrelated multi-tap early reflections
/// with a warm damped 4-channel Hadamard FDN and stereo Schroeder allpass diffusers.
public enum RoomBus {
    /// Default send level when a clip omits `send` in a scene with an active `RoomSpace`.
    /// The Voice stem sits slightly drier by default so intelligibility stays crisp.
    public static func effectiveSend(for ref: AudioRef, isReference: Bool) -> Double {
        if let explicit = ref.send, explicit.isFinite {
            return min(1, max(0, explicit))
        }
        return SoundStemRole.resolve(ref.role, isReference: isReference) == .voice ? 0.25 : 1.0
    }

    /// Render the wet stereo return for a shared post-stem-gain send bus.
    /// Deterministic, allocation-bounded, and guaranteed stable for all presets and parameter ranges.
    public static func renderReturn(_ sendBus: Stereo, room: RoomSpace) -> Stereo {
        let count = sendBus.count
        let mixGain = Float(room.effectiveMix)
        guard count > 0, mixGain > 1e-6, sendBus.peak > 1e-7 else {
            return Stereo(count: count)
        }

        let defaults = room.defaults
        let earlyWeight = Float(defaults.earlyWeight)
        let lateWeight = Float(defaults.lateWeight)
        let width = Float(room.effectiveWidth)
        let highpass = Float(exp(-2.0 * .pi * 90.0 / Stereo.rate))
        var left = Reflections(room, channel: .left)
        var right = Reflections(room, channel: .right)
        var tank = FeedbackTank(room)
        var out = Stereo(count: count)
        var hpL: Float = 0, hpR: Float = 0
        var prevL: Float = 0, prevR: Float = 0

        for i in 0..<count {
            // Remove DC and sub-bass before crossfeeding the two reflection paths.
            let rawL = sendBus.l[i], rawR = sendBus.r[i]
            hpL = highpass * (hpL + rawL - prevL)
            hpR = highpass * (hpR + rawR - prevR)
            prevL = rawL
            prevR = rawR
            let l = left.process(0.78 * hpL + 0.22 * hpR)
            let r = right.process(0.78 * hpR + 0.22 * hpL)
            let late = tank.process(l.diffused, r.diffused)
            let wetL = earlyWeight * l.early + lateWeight * late.left
            let wetR = earlyWeight * r.early + lateWeight * late.right

            let mid = 0.5 * (wetL + wetR)
            let side = 0.5 * (wetL - wetR)
            let finalL = (mid + width * side) * mixGain
            let finalR = (mid - width * side) * mixGain
            out.l[i] = finalL.isFinite ? finalL : 0
            out.r[i] = finalR.isFinite ? finalR : 0
        }
        return out
    }

    /// Decorrelated early reflections, then two Schroeder allpasses per side.
    private struct Reflections {
        enum Channel { case left, right }
        let taps: [(delay: Int, gain: Float)]
        let preDelay: Int
        let damping: Float
        var history: [Float]
        var cursor = 0
        var early: Float = 0
        var first: AllpassDelay
        var second: AllpassDelay

        init(_ room: RoomSpace, channel: Channel) {
            let paths: [(ms: Double, sign: Float)]
            switch channel {
            case .left:
                paths = [(7.3, 1), (13.7, -1), (21.1, 1), (29.3, -1), (38.9, 1), (49.1, -1), (61.7, 1), (74.3, -1)]
                first = AllpassDelay(length: 113, gain: 0.52)
                second = AllpassDelay(length: 337, gain: 0.52)
            case .right:
                paths = [(9.1, 1), (16.3, 1), (24.7, -1), (33.1, 1), (43.3, -1), (54.7, -1), (67.1, 1), (80.9, -1)]
                first = AllpassDelay(length: 131, gain: 0.52)
                second = AllpassDelay(length: 389, gain: 0.52)
            }
            let size = room.effectiveSize
            let scale = 0.50 + size
            let delay = room.defaults.preDelayMs * (0.65 + 0.70 * size)
            let decay = 25.0 + 45.0 * size
            func samples(_ ms: Double) -> Int { max(1, Int((ms * Stereo.rate / 1000.0).rounded())) }
            let gains = paths.map { $0.sign * Float(exp(-$0.ms * scale / decay)) }
            let norm = max(1e-5, sqrt(gains.reduce(Float(0)) { $0 + $1 * $1 }))
            taps = zip(paths, gains).map { path, gain in (samples(delay + path.ms * scale), (gain / norm) * 0.58) }
            preDelay = samples(delay)
            history = [Float](repeating: 0, count: max(preDelay, taps.map(\.delay).max() ?? 1) + 2)
            let cutoff = 11000.0 * pow(2200.0 / 11000.0, room.effectiveDamping)
            damping = Float(exp(-2.0 * .pi * cutoff / Stereo.rate))
        }

        // Inlining both per-sample stages keeps the cost of the split out of the render loop.
        @inline(__always)
        mutating func process(_ input: Float) -> (early: Float, diffused: Float) {
            history[cursor] = input
            var sum: Float = 0
            for tap in taps {
                let i = cursor - tap.delay
                sum += history[i < 0 ? i + history.count : i] * tap.gain
            }
            early = (1 - damping) * sum + damping * early
            let i = cursor - preDelay
            let delayed = history[i < 0 ? i + history.count : i]
            cursor += 1
            if cursor == history.count { cursor = 0 }
            return (early, second.process(first.process(delayed + 0.25 * early)))
        }
    }

    /// A damped delay line. The network reads all four modes before writing
    /// any of their mixed feedback back into the ring buffers.
    private struct FeedbackLine {
        let gain: Float
        var buffer: [Float]
        var index = 0
        var filtered: Float = 0

        init(length: Int, scale: Double, rt60: Double) {
            let n = max(128, Int((Double(length) * scale).rounded()))
            buffer = [Float](repeating: 0, count: n)
            gain = Float(min(0.985, pow(10.0, -3.0 * Double(n) / (rt60 * Stereo.rate))))
        }

        mutating func read(damping: Float) -> Float {
            filtered = (1 - damping) * buffer[index] + damping * filtered
            return filtered
        }

        mutating func write(_ input: Float, feedback: Float) {
            buffer[index] = input + gain * feedback
            index += 1
            if index == buffer.count { index = 0 }
        }
    }

    private struct FeedbackTank {
        var a, b, c, d: FeedbackLine
        let damping: Float

        init(_ room: RoomSpace) {
            let defaults = room.defaults
            let size = room.effectiveSize
            let rt60 = defaults.rt60Min + (defaults.rt60Max - defaults.rt60Min) * size
            let scale = 0.55 + 0.90 * size
            a = FeedbackLine(length: 1487, scale: scale, rt60: rt60)
            b = FeedbackLine(length: 1933, scale: scale, rt60: rt60)
            c = FeedbackLine(length: 2477, scale: scale, rt60: rt60)
            d = FeedbackLine(length: 3109, scale: scale, rt60: rt60)
            let cutoff = 10000.0 * pow(1400.0 / 10000.0, room.effectiveDamping)
            damping = Float(exp(-2.0 * .pi * cutoff / Stereo.rate))
        }

        @inline(__always)
        mutating func process(_ left: Float, _ right: Float) -> (left: Float, right: Float) {
            let d0 = a.read(damping: damping), d1 = b.read(damping: damping)
            let d2 = c.read(damping: damping), d3 = d.read(damping: damping)
            // Orthogonal 4x4 Hadamard feedback with asymmetric stereo injection.
            a.write(0.35 * left, feedback: 0.5 * (d0 + d1 + d2 + d3))
            b.write(0.35 * right, feedback: 0.5 * (d0 - d1 + d2 - d3))
            c.write(0.25 * (left + right), feedback: 0.5 * (d0 + d1 - d2 - d3))
            d.write(0.25 * (left - right), feedback: 0.5 * (d0 - d1 - d2 + d3))
            return (0.45 * (d0 + d2) + 0.25 * (d1 - d3), 0.45 * (d1 + d3) - 0.25 * (d0 - d2))
        }
    }

    private struct AllpassDelay {
        private var buffer: [Float]
        private var index = 0
        private let gain: Float

        init(length: Int, gain: Float) {
            self.buffer = [Float](repeating: 0, count: max(1, length))
            self.gain = gain
        }

        mutating func process(_ x: Float) -> Float {
            let delayed = buffer[index]
            let v = x + gain * delayed
            buffer[index] = v
            index += 1
            if index == buffer.count { index = 0 }
            return delayed - gain * v
        }
    }
}
