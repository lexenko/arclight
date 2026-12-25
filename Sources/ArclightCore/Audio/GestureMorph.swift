import Foundation

/// Moves a physical gesture through time, harmony and cuts. A local take is split into a dry
/// transient attack and a rub body; rub grains are repeated on a free→beat-locked clock and
/// drive a tuned two-pole modal resonator bank across the target chord tones.
public enum GestureMorph {
    public struct Spec: Equatable, Sendable {
        /// Free contact times in seconds from the part start, strictly increasing.
        public var contacts: [Double]
        /// Beat-locked target times paired in order with `contacts`, strictly increasing.
        public var beats: [Double]
        /// 0 keeps the free gesture and diffuse noise; 1 locks beats and rings the chord.
        public var lambda: Double
        /// 1-based contact index left out completely (pre-turn withholding).
        public var omitBeat: Int?
        /// 0-based contact indices pinned to their free time.
        public var lock: [Int]
        /// Target MIDI notes or chord tones driving the resonator bank.
        public var midi: [Double]
        /// Dry attack length kept untouched from the source contact.
        public var keepTransientMs: Double
        /// Rub region after the transient that supplies the repeated excitation.
        public var rubMs: Double
        /// Pitch scatter in cents at λ=0 and λ=1, seeded and bounded per contact.
        public var scatterCents: [Double]
        /// Resonator T60 decay in seconds.
        public var t60: Double
        /// Length of every returned lane in seconds.
        public var duration: Double
        /// Peak level of each returned lane in dBFS.
        public var peakDB: Double
        public var seed: UInt64

        public init(
            contacts: [Double], beats: [Double], lambda: Double = 0.5, omitBeat: Int? = nil,
            lock: [Int] = [], midi: [Double], keepTransientMs: Double = 24, rubMs: Double = 160,
            scatterCents: [Double] = [140, 4], t60: Double = 0.8, duration: Double = 2,
            peakDB: Double = -6, seed: UInt64 = 1
        ) {
            self.contacts = contacts
            self.beats = beats
            self.lambda = lambda
            self.omitBeat = omitBeat
            self.lock = lock
            self.midi = midi
            self.keepTransientMs = keepTransientMs
            self.rubMs = rubMs
            self.scatterCents = scatterCents
            self.t60 = t60
            self.duration = duration
            self.peakDB = peakDB
            self.seed = seed
        }
    }

    public struct Timing: Equatable, Sendable {
        /// Original contact indices of the sounding beats.
        public var active: [Int]
        /// Interpolated contact times of the sounding beats in seconds.
        public var times: [Double]
        /// Interpolated contact positions in samples at 48 kHz.
        public var samples: [Int]
        /// 1-based omitted beat and the time it would have occupied.
        public var omittedBeat: Int?
        public var omittedTime: Double?
    }

    public struct Outputs: Equatable, Sendable {
        public var transient: Stereo
        public var rub: Stereo
        public var harmony: Stereo
        public var timing: Timing
    }

    /// Resolves the free→beat interpolation, validates ordering after interpolation and
    /// removes an optional omitted beat.
    public static func timing(_ spec: Spec) throws -> Timing {
        try validate(spec)
        var raw: [Double] = []
        raw.reserveCapacity(spec.contacts.count)
        for (i, free) in spec.contacts.enumerated() {
            let beat = spec.beats[i]
            raw.append(spec.lock.contains(i) ? free : (1 - spec.lambda) * free + spec.lambda * beat)
        }
        var previousTime = -Double.infinity
        var previousSample = Int.min
        for (i, t) in raw.enumerated() {
            guard t.isFinite, t >= 0, t < spec.duration - 1 / Stereo.rate else {
                throw ModelError.invalid(
                    "Contact \(i + 1) at \(Format.number(t))s falls outside the \(spec.duration)s part.")
            }
            let sample = Int((t * Stereo.rate).rounded())
            guard t > previousTime + 1e-9, sample > previousSample else {
                throw ModelError.invalid(
                    "Contacts cross after interpolation at contact \(i + 1). Check lock, beats and lambda.")
            }
            previousTime = t
            previousSample = sample
        }
        var active: [Int] = []
        var times: [Double] = []
        var samples: [Int] = []
        var omittedTime: Double?
        for (i, t) in raw.enumerated() {
            if let omit = spec.omitBeat, omit == i + 1 {
                omittedTime = t
                continue
            }
            active.append(i)
            times.append(t)
            samples.append(Int((t * Stereo.rate).rounded()))
        }
        guard !times.isEmpty else { throw ModelError.invalid("Every contact is omitted; keep at least one beat.") }
        return Timing(
            active: active, times: times, samples: samples, omittedBeat: spec.omitBeat, omittedTime: omittedTime)
    }

    public static func validate(_ spec: Spec) throws {
        guard (1...256).contains(spec.contacts.count), spec.beats.count == spec.contacts.count else {
            throw ModelError.invalid("Give 1…256 free contacts and the same number of beat times.")
        }
        for (name, list) in [("contacts", spec.contacts), ("beats", spec.beats)] {
            var last = -1.0
            for (i, v) in list.enumerated() {
                guard v.isFinite, v >= 0, v > last else {
                    throw ModelError.invalid(
                        "\(name) must be finite, non-negative and strictly increasing (item \(i + 1)).")
                }
                last = v
            }
        }
        guard spec.lambda.isFinite, (0...1).contains(spec.lambda) else {
            throw ModelError.invalid("lambda must be 0…1 (0 free, 1 beat-locked).")
        }
        if let omit = spec.omitBeat, !(1...spec.contacts.count).contains(omit) {
            throw ModelError.invalid("omitBeat must be a 1-based contact index within the gesture.")
        }
        guard spec.lock.allSatisfy({ spec.contacts.indices.contains($0) }) else {
            throw ModelError.invalid("lock holds contact indices that do not exist.")
        }
        guard (1...128).contains(spec.midi.count) else {
            throw ModelError.invalid("Give 1…128 target MIDI notes.")
        }
        for note in spec.midi {
            let hz = 440 * pow(2, (note - 69) / 12)
            guard note.isFinite, (0...127).contains(note), hz >= 16, hz < Stereo.rate * 0.45 else {
                throw ModelError.invalid("Target MIDI notes must stay within 16 Hz…20 kHz.")
            }
        }
        guard spec.keepTransientMs.isFinite, (1...200).contains(spec.keepTransientMs) else {
            throw ModelError.invalid("keepTransientMs must be 1…200 ms.")
        }
        guard spec.rubMs.isFinite, (5...1000).contains(spec.rubMs) else {
            throw ModelError.invalid("rubMs must be 5…1000 ms.")
        }
        guard spec.scatterCents.count == 2, spec.scatterCents.allSatisfy({ $0.isFinite && (0...1200).contains($0) })
        else {
            throw ModelError.invalid("scatterCents needs two values 0…1200 cents (free, beat-locked).")
        }
        guard spec.t60.isFinite, (0.02...5).contains(spec.t60) else {
            throw ModelError.invalid("t60 must be 0.02…5 seconds.")
        }
        guard spec.duration.isFinite, spec.duration > 0.05, spec.duration <= 60 else {
            throw ModelError.invalid("duration must be 0.05…60 seconds.")
        }
        guard spec.peakDB.isFinite, (-60 ... -1).contains(spec.peakDB) else {
            throw ModelError.invalid("peakDB must be −60…−1 dBFS.")
        }
    }

    /// Renders the dry transient lane, the beat-locked rub lane and the tuned harmony lane.
    /// `contact` is the source take's attack time in seconds.
    public static func render(source: Stereo, contact: Double, spec: Spec) throws -> Outputs {
        let timing = try timing(spec)
        let rate = Stereo.rate
        guard source.count >= 16 else { throw ModelError.invalid("Source take is too short.") }
        guard contact.isFinite, contact >= 0 else {
            throw ModelError.invalid("contact must be seconds >= 0 in the take.")
        }
        let contactSample = Int((contact * rate).rounded())
        guard contactSample >= 0, contactSample < source.count else {
            throw ModelError.invalid("Contact falls outside the source take.")
        }
        guard source.peak > 0.00001 else { throw ModelError.invalid("Source take is silent.") }
        let total = Int((spec.duration * rate).rounded())
        let transientLength = max(1, Int((spec.keepTransientMs / 1000 * rate).rounded()))
        var transient = Stereo(count: total)
        // Find the rub body after the transient; fall back to the attack for very short clicks.
        var rubStart = contactSample + transientLength
        var rubEnd = min(source.count, rubStart + max(1, Int((spec.rubMs / 1000 * rate).rounded())))
        if rubEnd - rubStart < 16 || peak(source.l, rubStart..<max(rubStart, rubEnd)) < 0.000001 {
            rubStart = contactSample
            rubEnd = min(source.count, contactSample + max(transientLength, 16))
        }
        let rubLength = rubEnd - rubStart
        guard rubLength >= 2 else { throw ModelError.invalid("The take has no rub body after its transient.") }
        let grainLength = max(2, min(rubLength, max(48, Int(0.08 * rate))))
        let scatter = spec.scatterCents[0] + (spec.scatterCents[1] - spec.scatterCents[0]) * spec.lambda
        let attackFade = min(transientLength / 4, min(Int(0.004 * rate), 192))
        var excitationL = [Float](repeating: 0, count: total)
        var excitationR = [Float](repeating: 0, count: total)
        for (k, original) in timing.active.enumerated() {
            let start = timing.samples[k]
            // Dry transient lane: preserve the physical attack, taper only its tail.
            let count = max(0, min(transientLength, total - start))
            for j in 0..<count {
                let src = contactSample + j
                guard src < source.count else { break }
                var gain: Float = 1
                if attackFade > 0, j >= transientLength - attackFade {
                    gain = Float(transientLength - 1 - j) / Float(attackFade)
                }
                transient.l[start + j] += source.l[src] * gain
                transient.r[start + j] += source.r[src] * gain
            }
            // Rub excitation: seeded cursor inside the rub body, bounded scatter, filter before speed-up.
            var rng = SoundSynth.SplitMix(seed: spec.seed &+ UInt64(original + 1) &* 0x9E37_79B9_7F4A_7C15)
            let cents = scatter * rng.noise()
            let speed = pow(2, cents / 1200)
            let maxOrigin = max(0, rubLength - grainLength)
            let originOffset = min(maxOrigin, Int(rng.unit() * Double(maxOrigin + 1)))
            var segmentL = Array(source.l[rubStart..<rubEnd])
            var segmentR = Array(source.r[rubStart..<rubEnd])
            if speed > 1.0005 {
                let cutoff = 0.45 * rate / speed
                segmentL = lowpass(segmentL, cutoff: cutoff)
                segmentR = lowpass(segmentR, cutoff: cutoff)
            }
            let outLength = max(1, Int((Double(grainLength) / speed).rounded()))
            let rise = min(outLength / 4, Int(0.003 * rate))
            let fall = min(outLength / 2, Int(0.018 * rate))
            for j in 0..<outLength {
                let dest = start + j
                guard dest >= 0, dest < total else { continue }
                let pos = Double(j) * speed
                let index = originOffset + Int(pos)
                guard index < segmentL.count else { break }
                let next = min(segmentL.count - 1, index + 1)
                let frac = Float(pos - pos.rounded(.down))
                let sl = (1 - frac) * segmentL[index] + frac * segmentL[next]
                let sr = (1 - frac) * segmentR[index] + frac * segmentR[next]
                var envelope: Float = 1
                if rise > 0, j < rise { envelope = min(envelope, Float(j + 1) / Float(rise + 1)) }
                if fall > 0, j >= outLength - fall {
                    envelope = min(envelope, Float(outLength - 1 - j) / Float(fall + 1))
                }
                excitationL[dest] += sl * envelope
                excitationR[dest] += sr * envelope
            }
        }
        let excitationRMS = rms(excitationL, excitationR)
        guard excitationRMS > 0.000001 else {
            throw ModelError.invalid("Silent morph: the rub body produced no excitation.")
        }
        // Tuned two-pole modal resonator bank, one mode per chord tone. Each mode is energy
        // compensated to an equal share so high chord tones are as audible as low ones.
        let modes = Array(Set(spec.midi)).sorted()
        let pole = pow(10.0, -3.0 / (spec.t60 * rate))
        let pole2 = pole * pole
        let input = 1 - pole
        let modeTarget = excitationRMS / Double(modes.count).squareRoot()
        var ringL = [Float](repeating: 0, count: total)
        var ringR = [Float](repeating: 0, count: total)
        var modeL = [Double](repeating: 0, count: total)
        var modeR = [Double](repeating: 0, count: total)
        for note in modes {
            let hz = 440 * pow(2, (note - 69) / 12)
            let coefficient = 2 * pole * cos(2 * Double.pi * hz / rate)
            var y1L = 0.0, y2L = 0.0, y1R = 0.0, y2R = 0.0
            var energy = 0.0
            for i in 0..<total {
                let yl = input * Double(excitationL[i]) + coefficient * y1L - pole2 * y2L
                y2L = y1L
                y1L = yl
                modeL[i] = yl
                let yr = input * Double(excitationR[i]) + coefficient * y1R - pole2 * y2R
                y2R = y1R
                y1R = yr
                modeR[i] = yr
                energy += yl * yl + yr * yr
            }
            let modeRMS = (energy / Double(2 * total)).squareRoot()
            let gain = modeRMS > 1e-12 ? modeTarget / modeRMS : 0
            for i in 0..<total {
                let l = modeL[i] * gain
                let r = modeR[i] * gain
                guard l.isFinite, r.isFinite else { continue }
                ringL[i] += Float(l)
                ringR[i] += Float(r)
            }
        }
        let bankRMS = rms(ringL, ringR)
        if bankRMS > 1e-12 {
            let scale = Float(excitationRMS / bankRMS)
            for i in 0..<total {
                ringL[i] *= scale
                ringR[i] *= scale
            }
        }
        // Crossfade diffuse noise and ringing tone by cos/sin(πλ/2).
        let diffuseWeight = Float(cos(.pi * spec.lambda / 2))
        let ringWeight = Float(sin(.pi * spec.lambda / 2))
        var harmonyL = [Float](repeating: 0, count: total)
        var harmonyR = [Float](repeating: 0, count: total)
        for i in 0..<total {
            harmonyL[i] = diffuseWeight * excitationL[i] + ringWeight * ringL[i]
            harmonyR[i] = diffuseWeight * excitationR[i] + ringWeight * ringR[i]
        }
        // Correlated peaks can exceed either component; keep the sum near the larger peak.
        let bound =
            max(
                peak(excitationL, 0..<total), peak(excitationR, 0..<total),
                peak(ringL, 0..<total), peak(ringR, 0..<total)) * 1.05
        let sumPeak = max(peak(harmonyL, 0..<total), peak(harmonyR, 0..<total))
        if bound > 0.000001, sumPeak > bound {
            let scale = bound / sumPeak
            for i in 0..<total {
                harmonyL[i] *= scale
                harmonyR[i] *= scale
            }
        }
        var rub = Stereo(l: excitationL, r: excitationR)
        var harmony = Stereo(l: harmonyL, r: harmonyR)
        let endFade = min(total / 4, Int(0.01 * rate))
        if endFade > 1 {
            for i in 0..<endFade {
                let g = Float(0.5 + 0.5 * cos(.pi * Double(i + 1) / Double(endFade)))
                let at = total - 1 - i
                transient.l[at] *= g
                transient.r[at] *= g
                rub.l[at] *= g
                rub.r[at] *= g
                harmony.l[at] *= g
                harmony.r[at] *= g
            }
        }
        let target = pow(10, spec.peakDB / 20)
        normalize(&transient, peak: target)
        normalize(&rub, peak: target)
        normalize(&harmony, peak: target)
        return Outputs(transient: transient, rub: rub, harmony: harmony, timing: timing)
    }

    private static func lowpass(_ x: [Float], cutoff: Double) -> [Float] {
        let alpha = Float(1 - exp(-2 * Double.pi * min(max(cutoff, 200), Stereo.rate * 0.45) / Stereo.rate))
        var first: Float = 0
        var second: Float = 0
        var out = [Float](repeating: 0, count: x.count)
        for i in 0..<x.count {
            first += alpha * (x[i] - first)
            second += alpha * (first - second)
            out[i] = second
        }
        return out
    }

    private static func peak(_ x: [Float], _ range: Range<Int>) -> Float {
        let safe = range.clamped(to: 0..<x.count)
        var value: Float = 0
        for i in safe { value = max(value, abs(x[i])) }
        return value
    }

    private static func rms(_ a: [Float], _ b: [Float]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var sum = 0.0
        for i in 0..<a.count {
            let l = Double(a[i])
            let r = Double(b[i])
            sum += l * l + r * r
        }
        return (sum / Double(2 * a.count)).squareRoot()
    }

    private static func normalize(_ s: inout Stereo, peak target: Double) {
        let maximum = s.peak
        guard maximum > 0.000001, maximum.isFinite else { return }
        let gain = Float(target) / maximum
        for i in 0..<s.count {
            s.l[i] *= gain
            s.r[i] *= gain
        }
    }
}
