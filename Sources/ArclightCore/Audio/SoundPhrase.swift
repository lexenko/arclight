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

    public init(
        voice: String? = nil, sample: String? = nil, slice: [Double]? = nil, bpm: Double? = nil, notes: [[Double]],
        texture: SoundTexture? = nil, dynamics: [[Double]]? = nil
    ) {
        self.voice = voice
        self.sample = sample
        self.slice = slice
        self.bpm = bpm
        self.notes = notes
        self.texture = texture
        self.dynamics = dynamics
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
            return try texture.render(load(take.url), available: available)
        }
        guard available.isFinite, available > 0, (1...Self.maximumNotes).contains(notes.count),
            bpm.map({ (25...320).contains($0) }) ?? true
        else {
            throw ModelError.invalid(
                "A phrase needs 1…\(Self.maximumNotes) notes (received \(notes.count)), room to play and optional bpm 25…320."
            )
        }
        let unit = bpm.map { 60 / $0 } ?? 1
        let dynCurve = try parsedDynamics(unit: unit, available: min(available, 60))
        let synthVoice = sample == nil && slice == nil ? voice.flatMap(SynthVoice.init(rawValue:)) : nil
        let sources: [Take] = synthVoice == nil ? try takes(resolvedSample: resolvedSample) : []
        let limit = Int((min(available, 60) * Stereo.rate).rounded())
        var output = Stereo(count: 0)
        var repeats: [Int: Int] = [:]
        var originals: [URL: Stereo] = [:]
        // Reuse identical transpositions within this part. Bound both cache memory and total work.
        var tuned: [URL: [Double: Stereo]] = [:]
        var remainingCache = Int(24 * Stereo.rate)
        var budget = Int(480 * Stereo.rate)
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
            let beat = Int((row[0] * unit * Stereo.rate).rounded())
            let pan = row.count > 4 ? row[4] : 0
            let customAttack = row.count > 5 && row[5] > 0 ? row[5] * unit : nil
            let pre: Int
            let start: Int
            let count: Int
            let audio: Stereo
            if let sv = synthVoice {
                guard sv.pitchRange.contains(row[1]) else {
                    throw ModelError.invalid(
                        "Pitch \(row[1]) outside \(sv.rawValue) range \(Int(sv.pitchRange.lowerBound))…\(Int(sv.pitchRange.upperBound)) at note \(index+1)."
                    )
                }
                let gateSec = row.count >= 4 && row[3] > 0 ? row[3] * unit : sv.defaultDuration
                let maxSec = Double(limit - beat) / Stereo.rate
                guard maxSec > 0.01 else { throw ModelError.invalid("Note \(index+1) misses the clip.") }
                let clampedGate = min(gateSec, maxSec)
                let synthAudio = Self.renderSynthNote(
                    sv, midi: row[1], gateSeconds: clampedGate, attackSeconds: customAttack,
                    seed: UInt64(index &+ 1))
                pre = 0
                start = beat
                count = min(synthAudio.count, limit - start)
                audio = synthAudio
            } else {
                let nearest = sources.min { abs($0.pitch - row[1]) < abs($1.pitch - row[1]) }!
                let root = Int(nearest.pitch.rounded())
                let pool = sources.filter { Int($0.pitch.rounded()) == root }
                let take = pool[repeats[root, default: 0] % pool.count]
                repeats[root, default: 0] += 1
                let shift = row[1] - take.pitch
                guard abs(shift) <= 24 else {
                    throw ModelError.invalid(
                        "Pitch outside range at note \(index+1). Use MIDI for instruments, relative semitones ±24 for percussion, Foley or samples."
                    )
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
