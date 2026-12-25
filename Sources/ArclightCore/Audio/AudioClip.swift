import Foundation

public struct AudioClip: Equatable, Sendable {
    public var offset: Double
    public var trim: Double
    public var fileDuration: Double
    public var sceneDuration: Double
    public var gain: Double
    public var fadeIn: Double
    public var fadeOut: Double
    public var length: Double?
    public var pan: Double
    public var duck: Double
    public var speech: [ClosedRange<Double>]
    public var send: Double?
    public var loop: Bool?
    public var loopFade: Double?

    public static let duckAttack = 0.08, duckRelease = 0.4
    public static let defaultLoopFade = 0.35

    public init(_ a: AudioRef, fileDuration: Double, sceneDuration: Double, speech: [ClosedRange<Double>] = []) {
        pan = min(1, max(-1, a.pan ?? 0))
        duck = max(0, min(40, a.duck ?? 0))
        self.speech = duck > 0 ? speech : []
        offset = a.offset ?? 0
        trim = max(0, a.trim ?? 0)
        self.fileDuration = fileDuration
        self.sceneDuration = sceneDuration
        gain = a.gain ?? 1
        fadeIn = max(0, a.fadeIn ?? 0)
        fadeOut = max(0, a.fadeOut ?? 0)
        length = a.length.map { max(0, $0) }
        send = a.send.map { min(1, max(0, $0)) }
        loop = a.loop
        loopFade = a.loopFade.map { max(0, $0) }
    }

    public var isLooped: Bool { loop == true }
    public var effectiveLoopFade: Double { max(0, loopFade ?? Self.defaultLoopFade) }

    public var start: Double { offset }
    public var fadeOutStart: Double { max(audibleStart, audibleEnd - fadeOut) }
    public var end: Double {
        if loop == true {
            guard fileDuration - trim > 0 else { return offset }
            if let length { return offset + length }
            return max(offset, sceneDuration)
        }
        return offset + max(0, min(fileDuration - trim, length ?? .infinity))
    }
    public var audibleEnd: Double { min(end, sceneDuration) }
    public var audibleStart: Double { max(0, start) }

    public func filePosition(at t: Double) -> Double { trim + (t - offset) }

    public func envelope(at t: Double) -> Double {
        guard t >= audibleStart, t < audibleEnd else { return 0 }
        var g = gain
        if fadeIn > 0 { g *= min(1, (t - audibleStart) / fadeIn) }
        if fadeOut > 0 { g *= min(1, max(0, (audibleEnd - t) / fadeOut)) }
        if duck > 0, !speech.isEmpty { g *= pow(10, -duck * ducked(at: t) / 20) }
        return g
    }

    public func ducked(at t: Double) -> Double {
        var d = 0.0
        for p in speech {
            if t < p.lowerBound - Self.duckAttack || t > p.upperBound + Self.duckRelease { continue }
            if t < p.lowerBound {
                d = max(d, 1 - (p.lowerBound - t) / Self.duckAttack)
            } else if t <= p.upperBound {
                return 1
            } else {
                d = max(d, 1 - (t - p.upperBound) / Self.duckRelease)
            }
        }
        return d
    }

    public var panGains: (l: Double, r: Double) {
        guard pan != 0 else { return (1, 1) }
        let a = (pan + 1) * .pi / 4
        return (cos(a) * 2.0.squareRoot(), sin(a) * 2.0.squareRoot())
    }

    public struct Segment: Equatable, Sendable {
        public var fileStart: Double; public var delay: Double; public var duration: Double
    }

    public func segment(from t: Double, until: Double) -> Segment? {
        let stop = min(audibleEnd, until)
        let from = max(t, audibleStart)
        guard stop - from > 1e-3 else { return nil }
        return Segment(fileStart: filePosition(at: from), delay: from - t, duration: stop - from)
    }

    public static func frames(_ seg: Segment, sampleRate: Double, fileFrames: Int64) -> (start: Int64, count: Int64)? {
        let start = max(0, min(fileFrames, Int64((seg.fileStart * sampleRate).rounded())))
        let count = min(fileFrames - start, Int64((seg.duration * sampleRate).rounded()))
        return count > 0 ? (start, count) : nil
    }

    public func moved(to newStart: Double) -> (offset: Double, trim: Double) { (newStart, trim) }

    public func trimmedStart(to newStart: Double, minLength: Double = 0.05) -> (offset: Double, trim: Double) {
        // A loop's trim defines its repeating source. Moving the leading edge
        // starts that pattern later, even after many turns of a short source.
        if isLooped { return (min(newStart, end - minLength), trim) }
        let s = min(max(newStart, offset - trim), end - minLength)
        return (s, trim + (s - offset))
    }

    public static func gain(fromUnitY y: Double) -> Double { min(2, max(0, y * 2)) }
    public static func unitY(gain: Double) -> Double { min(1, max(0, gain / 2)) }

    /// Source times and equal-power gains used by both the streaming monitor and timeline.
    public func loopPosition(at t: Double) -> (head: Double, tail: Double?, headGain: Float, tailGain: Float)? {
        guard isLooped, t >= offset, fileDuration > trim,
            let p = Self.loopIndices(
                count: Int((fileDuration * Stereo.rate).rounded()), trimSamples: Int((trim * Stereo.rate).rounded()),
                sampleIndex: Int(((t - offset) * Stereo.rate).rounded()),
                fadeSamples: Int((effectiveLoopFade * Stereo.rate).rounded()))
        else { return nil }
        return (Double(p.head) / Stereo.rate, p.tail.map { Double($0) / Stereo.rate }, p.headGain, p.tailGain)
    }

    private static func loopIndices(
        count: Int, trimSamples: Int, sampleIndex k: Int, fadeSamples requestedFade: Int
    ) -> (head: Int, tail: Int?, headGain: Float, tailGain: Float)? {
        let trim = max(0, min(count, trimSamples))
        let srcCount = count - trim
        guard srcCount > 0, k >= 0 else { return nil }
        let fade = min(max(0, requestedFade), srcCount / 2)
        let stride = srcCount - fade
        let m = k % stride
        guard k >= stride, m < fade else { return (trim + m, nil, 1, 0) }
        let angle = (Double(m) + 0.5) / Double(fade) * (.pi * 0.5)
        return (trim + m, trim + stride + m, Float(sin(angle)), Float(cos(angle)))
    }

    public static func sampleLooped(
        _ file: Stereo, trimSamples: Int, sampleIndex k: Int, fadeSamples requestedFade: Int
    ) -> (l: Float, r: Float) {
        guard
            let p = loopIndices(count: file.count, trimSamples: trimSamples, sampleIndex: k, fadeSamples: requestedFade)
        else { return (0, 0) }
        guard let tail = p.tail else { return (file.l[p.head], file.r[p.head]) }
        return (
            p.tailGain * file.l[tail] + p.headGain * file.l[p.head],
            p.tailGain * file.r[tail] + p.headGain * file.r[p.head]
        )
    }

    public static func dB(_ g: Double) -> String {
        guard g > 0.0001 else { return "−∞ dB" }
        let d = 20 * log10(g)
        return String(format: "%@%.1f dB", d >= 0 ? "+" : "−", abs(d))
    }
}
