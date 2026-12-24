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

    public init(
        voice: String? = nil, sample: String? = nil, slice: [Double]? = nil, bpm: Double? = nil, notes: [[Double]],
        texture: SoundTexture? = nil
    ) {
        self.voice = voice
        self.sample = sample
        self.slice = slice
        self.bpm = bpm
        self.notes = notes
        self.texture = texture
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
        let sources = try takes(resolvedSample: resolvedSample)
        let limit = Int((min(available, 60) * Stereo.rate).rounded())
        var output = Stereo(count: 0)
        var repeats: [Int: Int] = [:]
        var originals: [URL: Stereo] = [:]
        // Reuse identical transpositions within this part. Bound both cache memory and total work.
        var tuned: [URL: [Double: Stereo]] = [:]
        var remainingCache = Int(24 * Stereo.rate)
        var budget = Int(480 * Stereo.rate)
        for (index, row) in notes.enumerated() {
            guard (3...5).contains(row.count), row.allSatisfy({ $0.isFinite }), row[0] >= 0,
                row[0] * unit < min(available, 60), (-60 ... -1).contains(row[2]),
                row.count < 4 || (0...60).contains(row[3]), row.count < 5 || (-1...1).contains(row[4])
            else {
                throw ModelError.invalid(
                    "Note \(index+1) needs [time, pitch, peak dBFS −60…−1, optional gate, optional pan ±1] inside the scene and first 60s of the part."
                )
            }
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
            let pre = Int((take.contact / speed * Stereo.rate).rounded())
            let beat = Int((row[0] * unit * Stereo.rate).rounded())
            let start = beat - pre
            let gate = row.count >= 4 && row[3] > 0 ? Int((row[3] * unit * Stereo.rate).rounded()) : limit
            let wanted = min(pre + gate, limit - start)
            let audio: Stereo
            if let cached = tuned[take.url]?[speed] {
                audio = cached
            } else {
                // Keep the converter's filter margin, but skip inaudible tails of long gated samples.
                let frames = Int(ceil(Double(wanted) * speed)) + 1024
                let whole = frames >= input.count || speed == 1
                let region = whole ? input : Stereo(l: Array(input.l.prefix(frames)), r: Array(input.r.prefix(frames)))
                audio = try Self.tune(region, by: speed, source: take.url)
                if whole && speed != 1 && audio.count <= remainingCache {
                    tuned[take.url, default: [:]][speed] = audio
                    remainingCache -= audio.count
                }
            }
            let count = min(wanted, audio.count)
            budget -= count
            guard budget >= 0 else { throw ModelError.invalid("Split this dense phrase into shorter parts.") }
            guard count > pre, beat < limit else { throw ModelError.invalid("Note \(index+1) misses the clip.") }
            let pan = row.count > 4 ? row[4] : 0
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
            for i in first..<count {
                let edge = min(1, Float(i - first) / 48, Float(count - 1 - i) / Float(fade))
                output.l[start + i] += audio.l[i] * left * edge
                output.r[start + i] += audio.r[i] * right * edge
            }
        }
        guard output.peak > 0.00001, output.peak.isFinite else {
            throw ModelError.invalid("Silent phrase. Check gate and contact.")
        }
        return output.peak > SceneMix.ceiling ? SceneMix.master(output) : output
    }

    public static func printAsset(_ audio: Stereo, id: String, store: ProjectStore) throws -> String {
        try store.createAsset(name: AudioFiles.slug(id) + ".wav") { try SceneMix.write(audio, to: $0) }
    }
}
