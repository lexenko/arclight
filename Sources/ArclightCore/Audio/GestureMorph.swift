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
        let locked = Set(spec.lock)
        var result = Timing(active: [], times: [], samples: [], omittedBeat: spec.omitBeat, omittedTime: nil)
        var previousTime = -Double.infinity
        var previousSample = Int.min
        for (i, free) in spec.contacts.enumerated() {
            let t = locked.contains(i) ? free : (1 - spec.lambda) * free + spec.lambda * spec.beats[i]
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
            if spec.omitBeat == i + 1 {
                result.omittedTime = t
                continue
            }
            result.active.append(i)
            result.times.append(t)
            result.samples.append(sample)
        }
        guard !result.times.isEmpty else {
            throw ModelError.invalid("Every contact is omitted; keep at least one beat.")
        }
        return result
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
            let hz = SoundSynth.frequency(midi: note)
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
}
