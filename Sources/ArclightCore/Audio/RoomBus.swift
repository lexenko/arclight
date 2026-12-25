import Foundation

/// Shared physical room space for a scene's post-stem-gain stereo send bus.
public struct RoomSpace: Codable, Equatable, Hashable, Sendable {
    public enum Preset: String, Codable, CaseIterable, Hashable, Sendable {
        case intimate
        case room
        case chamber
        case hall
        case cathedral
        case exterior
    }

    public var preset: Preset
    public var mix: Double?
    public var size: Double?
    public var damping: Double?
    public var width: Double?

    public init(
        preset: Preset = .room,
        mix: Double? = nil,
        size: Double? = nil,
        damping: Double? = nil,
        width: Double? = nil
    ) {
        self.preset = preset
        self.mix = mix
        self.size = size
        self.damping = damping
        self.width = width
    }

    enum CodingKeys: String, CodingKey {
        case preset, mix, size, damping, width
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preset = try c.decodeIfPresent(Preset.self, forKey: .preset) ?? .room
        mix = try c.decodeIfPresent(Double.self, forKey: .mix)
        size = try c.decodeIfPresent(Double.self, forKey: .size)
        damping = try c.decodeIfPresent(Double.self, forKey: .damping)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
    }

    struct Defaults: Sendable {
        let mix: Double
        let size: Double
        let damping: Double
        let width: Double
        let preDelayMs: Double
        let rt60Min: Double
        let rt60Max: Double
        let earlyWeight: Double
        let lateWeight: Double
    }

    var defaults: Defaults {
        switch preset {
        case .intimate:
            return Defaults(
                mix: 0.18, size: 0.22, damping: 0.62, width: 0.72,
                preDelayMs: 6, rt60Min: 0.30, rt60Max: 0.85, earlyWeight: 0.68, lateWeight: 0.36)
        case .room:
            return Defaults(
                mix: 0.24, size: 0.42, damping: 0.50, width: 0.82,
                preDelayMs: 10, rt60Min: 0.45, rt60Max: 1.50, earlyWeight: 0.58, lateWeight: 0.48)
        case .chamber:
            return Defaults(
                mix: 0.28, size: 0.58, damping: 0.42, width: 0.88,
                preDelayMs: 14, rt60Min: 0.70, rt60Max: 2.30, earlyWeight: 0.48, lateWeight: 0.58)
        case .hall:
            return Defaults(
                mix: 0.34, size: 0.76, damping: 0.36, width: 0.94,
                preDelayMs: 22, rt60Min: 1.10, rt60Max: 3.60, earlyWeight: 0.40, lateWeight: 0.68)
        case .cathedral:
            return Defaults(
                mix: 0.42, size: 0.94, damping: 0.28, width: 1.00,
                preDelayMs: 32, rt60Min: 1.80, rt60Max: 5.50, earlyWeight: 0.32, lateWeight: 0.78)
        case .exterior:
            return Defaults(
                mix: 0.16, size: 0.35, damping: 0.72, width: 0.90,
                preDelayMs: 18, rt60Min: 0.25, rt60Max: 0.90, earlyWeight: 0.74, lateWeight: 0.26)
        }
    }

    public var effectiveMix: Double { Self.clamp01(mix ?? defaults.mix) }
    public var effectiveSize: Double { Self.clamp01(size ?? defaults.size) }
    public var effectiveDamping: Double { Self.clamp01(damping ?? defaults.damping) }
    public var effectiveWidth: Double { Self.clamp01(width ?? defaults.width) }

    public func validated() throws -> RoomSpace {
        for (name, value) in [("mix", mix), ("size", size), ("damping", damping), ("width", width)] {
            if let value, !value.isFinite || !(0...1).contains(value) {
                throw ModelError.invalid("room.\(name) must be a finite number in 0…1")
            }
        }
        return self
    }

    private static func clamp01(_ v: Double) -> Double {
        guard v.isFinite else { return 0 }
        return min(1, max(0, v))
    }
}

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

        let rate = Stereo.rate
        let d = room.defaults
        let size = room.effectiveSize
        let damping = room.effectiveDamping
        let widthF = Float(room.effectiveWidth)
        let earlyWeight = Float(d.earlyWeight)
        let lateWeight = Float(d.lateWeight)

        // Input conditioning: gentle 1-pole high-pass (~90 Hz) removes DC and sub-bass mud from the room bus.
        let hpCoeff = Float(exp(-2.0 * .pi * 90.0 / rate))
        var hpPrevInL: Float = 0
        var hpPrevOutL: Float = 0
        var hpPrevInR: Float = 0
        var hpPrevOutR: Float = 0

        // Decorrelated stereo early reflections (8 prime-spaced image-source taps per channel).
        let erScale = 0.50 + 1.00 * size
        let preDelayMs = d.preDelayMs * (0.65 + 0.70 * size)
        let leftTapMs: [Double] = [7.3, 13.7, 21.1, 29.3, 38.9, 49.1, 61.7, 74.3]
        let rightTapMs: [Double] = [9.1, 16.3, 24.7, 33.1, 43.3, 54.7, 67.1, 80.9]
        let leftSigns: [Float] = [1, -1, 1, -1, 1, -1, 1, -1]
        let rightSigns: [Float] = [1, 1, -1, 1, -1, -1, 1, -1]

        let decayMs = 25.0 + 45.0 * size
        let leftDelays = leftTapMs.map { max(1, Int(((preDelayMs + $0 * erScale) * rate / 1000.0).rounded())) }
        let rightDelays = rightTapMs.map { max(1, Int(((preDelayMs + $0 * erScale) * rate / 1000.0).rounded())) }

        let rawLeftGains = zip(leftTapMs, leftSigns).map { ms, sign in
            sign * Float(exp(-ms * erScale / decayMs))
        }
        let rawRightGains = zip(rightTapMs, rightSigns).map { ms, sign in
            sign * Float(exp(-ms * erScale / decayMs))
        }
        let normL = max(1e-5, sqrt(rawLeftGains.reduce(Float(0)) { $0 + $1 * $1 }))
        let normR = max(1e-5, sqrt(rawRightGains.reduce(Float(0)) { $0 + $1 * $1 }))
        let leftGains = rawLeftGains.map { ($0 / normL) * 0.58 }
        let rightGains = rawRightGains.map { ($0 / normR) * 0.58 }

        let preDelaySamples = max(1, Int((preDelayMs * rate / 1000.0).rounded()))
        let erBufLen = max(preDelaySamples, max(leftDelays.max() ?? 1, rightDelays.max() ?? 1)) + 2
        var erBufL = [Float](repeating: 0, count: erBufLen)
        var erBufR = [Float](repeating: 0, count: erBufLen)
        var erWrite = 0

        // Warm wall-absorption low-pass on early reflections.
        let erCutoff = 11000.0 * pow(2200.0 / 11000.0, damping)
        let erLpCoeff = Float(exp(-2.0 * .pi * erCutoff / rate))
        let erLpOneMinus = 1.0 - erLpCoeff
        var erLpL: Float = 0
        var erLpR: Float = 0

        // Stereo input allpass diffusers (two cascaded Schroeder allpasses per channel).
        var apL1 = AllpassDelay(length: 113, gain: 0.52)
        var apL2 = AllpassDelay(length: 337, gain: 0.52)
        var apR1 = AllpassDelay(length: 131, gain: 0.52)
        var apR2 = AllpassDelay(length: 389, gain: 0.52)

        // 4-channel Hadamard FDN with coprime delay lengths scaled by room size.
        let rt60 = d.rt60Min + (d.rt60Max - d.rt60Min) * size
        let fdnScale = 0.55 + 0.90 * size
        let baseLengths = [1487, 1933, 2477, 3109]
        let fdnLengths = baseLengths.map { max(128, Int((Double($0) * fdnScale).rounded())) }
        let fdnGains = fdnLengths.map { len -> Float in
            Float(min(0.985, pow(10.0, -3.0 * Double(len) / (rt60 * rate))))
        }

        // Per-line feedback damping low-pass filter (exponential cutoff 10 kHz -> 1.4 kHz).
        let fdnCutoff = 10000.0 * pow(1400.0 / 10000.0, damping)
        let fdnLpCoeff = Float(exp(-2.0 * .pi * fdnCutoff / rate))
        let fdnLpOneMinus = 1.0 - fdnLpCoeff

        var line0 = [Float](repeating: 0, count: fdnLengths[0])
        var line1 = [Float](repeating: 0, count: fdnLengths[1])
        var line2 = [Float](repeating: 0, count: fdnLengths[2])
        var line3 = [Float](repeating: 0, count: fdnLengths[3])
        var p0 = 0, p1 = 0, p2 = 0, p3 = 0
        let n0 = fdnLengths[0], n1 = fdnLengths[1], n2 = fdnLengths[2], n3 = fdnLengths[3]
        let g0 = fdnGains[0], g1 = fdnGains[1], g2 = fdnGains[2], g3 = fdnGains[3]
        var lp0: Float = 0, lp1: Float = 0, lp2: Float = 0, lp3: Float = 0

        var out = Stereo(count: count)
        let tapCount = leftDelays.count

        for i in 0..<count {
            let rawL = sendBus.l[i]
            let rawR = sendBus.r[i]

            // 1-pole high-pass conditioning
            let hpL = hpCoeff * (hpPrevOutL + rawL - hpPrevInL)
            hpPrevInL = rawL
            hpPrevOutL = hpL
            let hpR = hpCoeff * (hpPrevOutR + rawR - hpPrevInR)
            hpPrevInR = rawR
            hpPrevOutR = hpR

            // Write cross-coupled stereo signal into early-reflection ring buffer
            erBufL[erWrite] = 0.78 * hpL + 0.22 * hpR
            erBufR[erWrite] = 0.78 * hpR + 0.22 * hpL

            var erSumL: Float = 0
            var erSumR: Float = 0
            for t in 0..<tapCount {
                var idxL = erWrite - leftDelays[t]
                if idxL < 0 { idxL += erBufLen }
                erSumL += erBufL[idxL] * leftGains[t]

                var idxR = erWrite - rightDelays[t]
                if idxR < 0 { idxR += erBufLen }
                erSumR += erBufR[idxR] * rightGains[t]
            }

            erLpL = erLpOneMinus * erSumL + erLpCoeff * erLpL
            erLpR = erLpOneMinus * erSumR + erLpCoeff * erLpR

            var preIdx = erWrite - preDelaySamples
            if preIdx < 0 { preIdx += erBufLen }
            let preL = erBufL[preIdx]
            let preR = erBufR[preIdx]

            erWrite += 1
            if erWrite == erBufLen { erWrite = 0 }

            // Diffuse pre-delayed signal + gentle ER feed into late tank
            let diffL = apL2.process(apL1.process(preL + 0.25 * erLpL))
            let diffR = apR2.process(apR1.process(preR + 0.25 * erLpR))

            // Read and damp the 4 FDN delay lines
            lp0 = fdnLpOneMinus * line0[p0] + fdnLpCoeff * lp0
            lp1 = fdnLpOneMinus * line1[p1] + fdnLpCoeff * lp1
            lp2 = fdnLpOneMinus * line2[p2] + fdnLpCoeff * lp2
            lp3 = fdnLpOneMinus * line3[p3] + fdnLpCoeff * lp3

            let d0 = lp0, d1 = lp1, d2 = lp2, d3 = lp3

            // Orthogonal 4x4 Hadamard feedback mixing
            let h0 = 0.5 * (d0 + d1 + d2 + d3)
            let h1 = 0.5 * (d0 - d1 + d2 - d3)
            let h2 = 0.5 * (d0 + d1 - d2 - d3)
            let h3 = 0.5 * (d0 - d1 - d2 + d3)

            // Asymmetric stereo injection into the 4 FDN modes
            line0[p0] = 0.35 * diffL + g0 * h0
            line1[p1] = 0.35 * diffR + g1 * h1
            line2[p2] = 0.25 * (diffL + diffR) + g2 * h2
            line3[p3] = 0.25 * (diffL - diffR) + g3 * h3

            p0 += 1; if p0 == n0 { p0 = 0 }
            p1 += 1; if p1 == n1 { p1 = 0 }
            p2 += 1; if p2 == n2 { p2 = 0 }
            p3 += 1; if p3 == n3 { p3 = 0 }

            // Decorrelated stereo tap-out from FDN
            let lateL = 0.45 * (d0 + d2) + 0.25 * (d1 - d3)
            let lateR = 0.45 * (d1 + d3) - 0.25 * (d0 - d2)

            let wetL = earlyWeight * erLpL + lateWeight * lateL
            let wetR = earlyWeight * erLpR + lateWeight * lateR

            // Mid/side stereo width control and room return level
            let mid = 0.5 * (wetL + wetR)
            let side = 0.5 * (wetL - wetR)
            let finalL = (mid + widthF * side) * mixGain
            let finalR = (mid - widthF * side) * mixGain

            out.l[i] = finalL.isFinite ? finalL : 0
            out.r[i] = finalR.isFinite ? finalR : 0
        }

        return out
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
