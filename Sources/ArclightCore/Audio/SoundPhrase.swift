import AVFoundation
import Accelerate
import ArclightPrompts
import Foundation

/// Performance instructions accompany the printed WAV for later revisions. Playback always
/// uses the WAV and never executes a recipe from an opened document.
public struct SoundPhrase: Codable, Equatable, Sendable {
    public static let maximumNotes = 256

    public let voice: String?
    public let sample: String?
    public let slice: [Double]?
    public let bpm: Double?
    public let notes: [[Double]]
    public let texture: SoundTexture?
    public let dynamics: [[Double]]?
    public let effort: Double?
    public let glideMs: Double?
    public let legato: Bool?
    public let translate: String?
    public let seed: Int?

    public init(
        voice: String? = nil, sample: String? = nil, slice: [Double]? = nil, bpm: Double? = nil, notes: [[Double]],
        texture: SoundTexture? = nil, dynamics: [[Double]]? = nil, effort: Double? = nil, glideMs: Double? = nil,
        legato: Bool? = nil, translate: String? = nil, seed: Int? = nil
    ) {
        self.voice = voice
        self.sample = sample
        self.slice = slice
        self.bpm = bpm
        self.notes = notes
        self.texture = texture
        self.dynamics = dynamics
        self.effort = effort
        self.glideMs = glideMs
        self.legato = legato
        self.translate = translate
        self.seed = seed
    }

    /// Map a note's peak dBFS (−40…−4) onto a continuous effort 0…1.
    public static func effort(forPeakDB db: Double) -> Double {
        min(1, max(0, (db + 40) / 36))
    }

    private struct Take {
        let url: URL
        let pitch: Double
        let contact: Double
    }

    private func takes(resolvedSample: URL?) throws -> [Take] {
        if let voice, sample == nil, slice == nil {
            if let take = MotionRecording.find(voice) {
                return [Take(url: take.asset, pitch: 0, contact: SoundLibrary.motionItem(take).contact ?? 0)]
            }
            if let f = Foley.recordings.first(where: { $0.id == voice }) {
                return [Take(url: f.asset, pitch: 0, contact: f.contact ?? 0)]
            }
            let matches = InstrumentTake.all.filter { $0.voice == voice }
            guard !matches.isEmpty else { throw ModelError.invalid("Unknown instrument '\(voice)'. See guide(sound).") }
            return matches.map { Take(url: $0.asset, pitch: $0.midi, contact: $0.contact) }
        }
        guard voice == nil, sample != nil, let resolvedSample, let slice, slice.count == 3,
            slice.allSatisfy({ $0.isFinite }), slice[0] >= 0, slice[0] <= slice[1], slice[1] < slice[2],
            slice[2] - slice[0] <= 8
        else { throw ModelError.invalid("Use one voice or sample with slice [start, contact, end] up to 8s.") }
        return [Take(url: resolvedSample, pitch: 0, contact: slice[1] - slice[0])]
    }

    private func pitchError(_ pitch: Double, note: Int, sources: [Take]) -> ModelError {
        let label = voice ?? "sample"
        let roots = sources.map(\.pitch)
        let advice: String
        if let low = roots.min(), let high = roots.max(), high > 0 {
            advice =
                "Recorded MIDI roots span \(Format.number(low))…\(Format.number(high)). Use a pitch within 24 semitones of a root or choose a different voice."
        } else {
            advice = "Use a relative shift from −24 to +24 semitones. Zero plays the original recording."
        }
        return .invalid("\(label) note \(note), pitch \(Format.number(pitch)) is out of range. \(advice)")
    }

    /// Read just the region requested, including when sampling a long music track.
    private func load(_ url: URL) throws -> Stereo {
        guard let slice else { return try Stereo.read(url) }
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        guard rate <= 384000, file.processingFormat.channelCount <= 8,
            slice[2] <= Double(file.length) / rate + 0.00001
        else {
            throw ModelError.invalid("Sample slice is outside the recording or unsupported.")
        }
        let frames = AVAudioFrameCount(((slice[2] - slice[0]) * rate).rounded())
        guard frames > 1, let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames)
        else { throw ModelError.invalid("Empty sample slice.") }
        file.framePosition = AVAudioFramePosition((slice[0] * rate).rounded())
        try file.read(into: buf)
        return try Stereo.read(buf, source: url)
    }

    /// Resampling preserves transient shape and scales attack, pitch and release together.
    private static func tune(_ input: Stereo, by speed: Double, source: URL) throws -> Stereo {
        if speed == 1 { return input }
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: Stereo.rate * speed, channels: 2),
            let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(input.count)),
            let data = buf.floatChannelData
        else { throw ModelError.invalid("Cannot tune sample.") }
        buf.frameLength = buf.frameCapacity
        input.l.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: input.count) }
        input.r.withUnsafeBufferPointer { data[1].update(from: $0.baseAddress!, count: input.count) }
        return try Stereo.read(buf, source: source)
    }

    public func render(resolvedSample: URL? = nil, available: Double) throws -> Stereo {
        if let texture {
            guard available.isFinite, available > 0, bpm == nil, notes.isEmpty,
                sample != nil || voice?.hasPrefix("foley-") == true || voice.flatMap(MotionRecording.find) != nil,
                let take = try takes(resolvedSample: resolvedSample).first
            else {
                throw ModelError.invalid(
                    "Use texture with a Foley or motion voice or sample and slice, without notes or bpm.")
            }
            try validatePerformance()
            let dynCurve = try parsedDynamics(unit: 1, available: min(available, 30))
            let audio = try texture.render(load(take.url), available: available, dynamics: dynCurve)
            guard audio.peak > 0.00001, audio.peak.isFinite else {
                throw ModelError.invalid("Silent texture. Check source, pressure and dynamics.")
            }
            return audio
        }
        guard available.isFinite, available > 0, (1...Self.maximumNotes).contains(notes.count),
            bpm.map({ (25...320).contains($0) }) ?? true
        else {
            throw ModelError.invalid(
                "A phrase needs 1…\(Self.maximumNotes) notes (received \(notes.count)), room to play and optional bpm 25…320."
            )
        }
        try validatePerformance()
        let unit = bpm.map { 60 / $0 } ?? 1
        let dynCurve = try parsedDynamics(unit: unit, available: min(available, 60))
        let namedVoice = sample == nil && slice == nil ? voice : nil
        let synthVoice = namedVoice.flatMap(SynthVoice.init(rawValue:))
        let instrument = namedVoice.flatMap(PlayedInstrument.init(rawValue:))
        let contactVoice = namedVoice.flatMap(ContactVoice.init(rawValue:))
        let sources: [Take] =
            synthVoice == nil && instrument == nil && contactVoice == nil
            ? try takes(resolvedSample: resolvedSample) : []
        let limit = Int((min(available, 60) * Stereo.rate).rounded())
        var output = Stereo(count: 0)
        var originals: [URL: Stereo] = [:]
        // Reuse identical transpositions within this part. Bound both cache memory and total work.
        var tuned: [URL: [Double: Stereo]] = [:]
        var remainingCache = Int(24 * Stereo.rate)
        var budget = Int(480 * Stereo.rate)
        // Validate every row before allocating or synthesising anything.
        for (index, row) in notes.enumerated() {
            guard (3...6).contains(row.count), row.allSatisfy({ $0.isFinite }), row[0] >= 0,
                row[0] * unit < min(available, 60), (-60 ... -1).contains(row[2]),
                row.count < 4 || (0...60).contains(row[3]), row.count < 5 || (-1...1).contains(row[4]),
                row.count < 6 || (0...30).contains(row[5])
            else {
                throw ModelError.invalid(
                    "Note \(index+1) needs [time, pitch, peak dBFS −60…−1, optional gate, optional pan ±1, optional attack] inside the scene and first 60s of the part."
                )
            }
            if let sv = synthVoice, !sv.pitchRange.contains(row[1]) {
                throw ModelError.invalid(
                    "Pitch \(row[1]) outside \(sv.rawValue) range \(Int(sv.pitchRange.lowerBound))…\(Int(sv.pitchRange.upperBound)) at note \(index+1)."
                )
            }
            if let instrument, !instrument.pitchRange.contains(row[1]) {
                throw ModelError.invalid(
                    "\(instrument.rawValue) needs MIDI \(Int(instrument.pitchRange.lowerBound))…\(Int(instrument.pitchRange.upperBound)) at note \(index+1)."
                )
            }
            if let contactVoice, abs(row[1]) > 1 {
                throw ModelError.invalid(
                    "\(contactVoice.rawValue) note \(index+1) uses ±1 semitone of body tuning. Use 0 and vary peak dBFS for the force of the strike."
                )
            }
            if !sources.isEmpty {
                let nearest = sources.min { abs($0.pitch - row[1]) < abs($1.pitch - row[1]) }!
                let shift = row[1] - nearest.pitch
                guard abs(shift) <= 24 else {
                    throw pitchError(row[1], note: index + 1, sources: sources)
                }
            }
        }
        // Stable per-event seeds: an earlier inserted note must not reseed later events.
        let baseSeed = UInt64(bitPattern: Int64(seed ?? 0))
        var seeds = [UInt64](repeating: 0, count: notes.count)
        var occurrences: [UInt64: Int] = [:]
        for (index, row) in notes.enumerated() {
            let beat = Int((row[0] * unit * Stereo.rate).rounded())
            let gateSamples = row.count >= 4 && row[3] > 0 ? Int((row[3] * unit * Stereo.rate).rounded()) : 0
            let key = Self.eventHash(
                voice: synthVoice?.rawValue ?? voice ?? "sample", beat: beat, pitch: row[1], gate: gateSamples)
            let ordinal = occurrences[key, default: 0]
            occurrences[key] = ordinal + 1
            seeds[index] = Self.eventSeed(
                base: baseSeed, voice: synthVoice?.rawValue ?? voice ?? "sample", beat: beat, pitch: row[1],
                gate: gateSamples, ordinal: ordinal)
        }
        let contacts = try contactVoice?.prepare(notes: notes, effort: effort, seeds: seeds)
        // Smooth pitch glides between connected monophonic events of the same part.
        var glideFrom = [Double?](repeating: nil, count: notes.count)
        var glideSeconds = [Double](repeating: 0, count: notes.count)
        if let defaultDuration = synthVoice?.defaultDuration ?? instrument?.defaultDuration,
            glideMs != nil || legato == true
        {
            let order = notes.indices.sorted {
                let a = notes[$0][0], b = notes[$1][0]
                return a == b ? $0 < $1 : a < b
            }
            for (position, index) in order.enumerated() {
                let row = notes[index]
                let time = row[0] * unit
                let gateSelf = row.count >= 4 && row[3] > 0 ? row[3] * unit : defaultDuration
                guard position > 0 else { continue }
                var previous: Int?
                for earlier in stride(from: position - 1, through: 0, by: -1) {
                    let other = notes[order[earlier]]
                    if abs(other[0] * unit - time) < 1e-6 { continue }
                    if abs(other[1] - row[1]) < 1e-6 { continue }
                    previous = order[earlier]
                    break
                }
                guard let prevIndex = previous else { continue }
                let prev = notes[prevIndex]
                let prevGate = prev.count >= 4 && prev[3] > 0 ? prev[3] * unit : defaultDuration
                let gap = time - prev[0] * unit
                guard gap > 0, gap <= prevGate + 0.15 else { continue }
                let ms = glideMs ?? (legato == true ? 55 : 0)
                guard ms > 0 else { continue }
                glideFrom[index] = prev[1]
                glideSeconds[index] = min(ms / 1000, max(0.005, gateSelf * 0.9))
            }
        }
        for (index, row) in notes.enumerated() {
            let beat = Int((row[0] * unit * Stereo.rate).rounded())
            let pan = row.count > 4 ? row[4] : 0
            let customAttack = row.count > 5 && row[5] > 0 ? row[5] * unit : nil
            let pre: Int
            let start: Int
            let count: Int
            let audio: Stereo
            if let contacts {
                audio = contacts.render(
                    index: index, effort: effort ?? Self.effort(forPeakDB: row[2]), pitch: row[1], seed: seeds[index])
                pre = contacts.contact
                start = beat - pre
                let gate = row.count >= 4 && row[3] > 0 ? Int((row[3] * unit * Stereo.rate).rounded()) : limit
                count = min(pre + gate, limit - start, audio.count)
            } else if let instrument {
                pre = 0
                start = beat
                let gate = row.count >= 4 && row[3] > 0 ? row[3] * unit : instrument.defaultDuration
                audio = try instrument.render(
                    midi: row[1], gate: gate, effort: effort ?? Self.effort(forPeakDB: row[2]), seed: seeds[index],
                    glideFrom: glideFrom[index], glideSeconds: glideSeconds[index], limit: limit - beat,
                    cache: &originals)
                count = audio.count
            } else if let sv = synthVoice {
                let gateSec = row.count >= 4 && row[3] > 0 ? row[3] * unit : sv.defaultDuration
                let maxSec = Double(limit - beat) / Stereo.rate
                guard maxSec > 0.01 else { throw ModelError.invalid("Note \(index+1) misses the clip.") }
                let clampedGate = min(gateSec, maxSec)
                let noteEffort = effort ?? Self.effort(forPeakDB: row[2])
                let synthAudio = Self.renderSynthNote(
                    sv, midi: row[1], gateSeconds: clampedGate, attackSeconds: customAttack,
                    seed: seeds[index], effort: noteEffort, glideFrom: glideFrom[index],
                    glideSeconds: glideSeconds[index], translate: translate)
                pre = 0
                start = beat
                count = min(synthAudio.count, limit - start)
                audio = synthAudio
            } else {
                let nearest = sources.min { abs($0.pitch - row[1]) < abs($1.pitch - row[1]) }!
                let root = Int(nearest.pitch.rounded())
                let pool = sources.filter { Int($0.pitch.rounded()) == root }
                let take = pool[Int(seeds[index] % UInt64(pool.count))]
                let shift = row[1] - take.pitch
                guard abs(shift) <= 24 else {
                    throw pitchError(row[1], note: index + 1, sources: sources)
                }
                let speed = pow(2, shift / 12)
                if originals[take.url] == nil { originals[take.url] = try load(take.url) }
                let input = originals[take.url]!
                pre = Int((take.contact / speed * Stereo.rate).rounded())
                start = beat - pre
                let gate = row.count >= 4 && row[3] > 0 ? Int((row[3] * unit * Stereo.rate).rounded()) : limit
                let wanted = min(pre + gate, limit - start)
                if let cached = tuned[take.url]?[speed] {
                    audio = cached
                } else {
                    // Keep the converter's filter margin, but skip inaudible tails of long gated samples.
                    let frames = Int(ceil(Double(wanted) * speed)) + 1024
                    let whole = frames >= input.count || speed == 1
                    let region =
                        whole ? input : Stereo(l: Array(input.l.prefix(frames)), r: Array(input.r.prefix(frames)))
                    audio = try Self.tune(region, by: speed, source: take.url)
                    if whole && speed != 1 && audio.count <= remainingCache {
                        tuned[take.url, default: [:]][speed] = audio
                        remainingCache -= audio.count
                    }
                }
                count = min(wanted, audio.count)
            }
            budget -= count
            guard budget >= 0 else { throw ModelError.invalid("Split this dense phrase into shorter parts.") }
            guard count > pre, beat < limit else { throw ModelError.invalid("Note \(index+1) misses the clip.") }
            let first = max(0, -start)
            // Measure only the audible region. A louder hit later in a recording or cache
            // reuse after a longer note must not change the level of this gesture.
            let peak = max(vDSP.maximumMagnitude(audio.l[first..<count]), vDSP.maximumMagnitude(audio.r[first..<count]))
            let volume = Float(pow(10, row[2] / 20)) / max(0.0001, peak)
            let left = volume * Float(sqrt(1 - pan)), right = volume * Float(sqrt(1 + pan))
            let extra = start + count - output.count
            if extra > 0 {
                output.l.append(contentsOf: repeatElement(0, count: extra))
                output.r.append(contentsOf: repeatElement(0, count: extra))
            }
            let fade = max(1, min(3600, (count - pre) / 4))
            let attackFrames: Int
            if synthVoice != nil {
                attackFrames = 48
            } else if let customAttack {
                attackFrames = max(48, min(count - first, Int((customAttack * Stereo.rate).rounded())))
            } else {
                attackFrames = 48
            }
            for i in first..<count {
                let atk: Float
                if customAttack != nil && synthVoice == nil && i - first < attackFrames {
                    let x = Double(i - first) / Double(attackFrames)
                    atk = Float(0.5 - 0.5 * cos(.pi * x))
                } else {
                    atk = min(1, Float(i - first) / 48)
                }
                let edge = min(atk, Float(count - 1 - i) / Float(fade))
                output.l[start + i] += audio.l[i] * left * edge
                output.r[start + i] += audio.r[i] * right * edge
            }
        }
        if !dynCurve.isEmpty {
            applyDynamics(dynCurve, to: &output)
        }
        guard output.peak > 0.00001, output.peak.isFinite else {
            throw ModelError.invalid("Silent phrase. Check gate and contact.")
        }
        return output.peak > SceneMix.ceiling ? SceneMix.master(output) : output
    }

    private func validatePerformance() throws {
        if let effort, !(effort.isFinite && (0...1).contains(effort)) {
            throw ModelError.invalid("effort needs 0…1.")
        }
        if let glideMs, !(glideMs.isFinite && (0...2000).contains(glideMs)) {
            throw ModelError.invalid("glideMs needs 0…2000 ms.")
        }
        if let translate, translate != "small" {
            throw ModelError.invalid("translate supports only \"small\".")
        }
    }

    private static func eventHash(voice: String, beat: Int, pitch: Double, gate: Int) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            h ^= value
            h = h &* 0x0000_0100_0000_01B3
            h ^= h >> 29
        }
        for byte in voice.utf8 { mix(UInt64(byte)) }
        mix(UInt64(bitPattern: Int64(beat)))
        mix(UInt64(bitPattern: Int64((pitch * 1000).rounded())))
        mix(UInt64(bitPattern: Int64(gate)))
        return h
    }

    private static func eventSeed(
        base: UInt64, voice: String, beat: Int, pitch: Double, gate: Int, ordinal: Int
    ) -> UInt64 {
        var h = eventHash(voice: voice, beat: beat, pitch: pitch, gate: gate) ^ base
        h = h &* 0x9E37_79B9_7F4A_7C15
        h ^= UInt64(bitPattern: Int64(ordinal)) &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 31
        h = h &* 0x94D0_49BB_1331_11EB
        h ^= h >> 29
        return h == 0 ? 1 : h
    }

    private func parsedDynamics(unit: Double, available: Double) throws -> [(Double, Double)] {
        guard let dynamics else { return [] }
        guard (2...48).contains(dynamics.count) else {
            throw ModelError.invalid("dynamics needs 2…48 [time, level] points (level 0…2).")
        }
        var points: [(Double, Double)] = []
        var prev = -1.0
        for p in dynamics {
            guard p.count == 2, p.allSatisfy(\.isFinite), p[0] >= 0, p[0] > prev,
                p[0] * unit <= available + 0.001, (0...2).contains(p[1])
            else {
                throw ModelError.invalid("dynamics needs increasing [time, level 0…2] inside the phrase.")
            }
            prev = p[0]
            points.append((p[0] * unit, p[1]))
        }
        return points
    }

    private func applyDynamics(_ points: [(Double, Double)], to output: inout Stereo) {
        guard !points.isEmpty, output.count > 0 else { return }
        let sr = Stereo.rate
        var k = 0
        for i in 0..<output.count {
            let t = Double(i) / sr
            while k + 2 < points.count && points[k + 1].0 <= t { k += 1 }
            let g: Double
            if t <= points[0].0 {
                g = points[0].1
            } else if t >= points[points.count - 1].0 {
                g = points[points.count - 1].1
            } else {
                let (t0, g0) = points[k], (t1, g1) = points[k + 1]
                let x = t1 > t0 ? max(0, min(1, (t - t0) / (t1 - t0))) : 1
                g = g0 + (g1 - g0) * x
            }
            let fg = Float(g)
            output.l[i] *= fg
            output.r[i] *= fg
        }
    }

    public static func printAsset(_ audio: Stereo, id: String, store: ProjectStore) throws -> String {
        try store.createAsset(name: AudioFiles.slug(id) + ".wav") { try SceneMix.write(audio, to: $0) }
    }
}
