import AVFoundation
import ArclightPrompts
import Foundation

extension SoundPhrase {
    struct Take {
        let url: URL
        let pitch: Double
        let contact: Double
    }

    func takes(resolvedSample: URL?) throws -> [Take] {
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

    func pitchError(_ pitch: Double, note: Int, sources: [Take]) -> ModelError {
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
    func load(_ url: URL) throws -> Stereo {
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

    /// Cache only complete transpositions. A short, gated prefix cannot be
    /// reused for a longer note, even if the source and pitch are identical.
    struct SamplePlayer {
        let phrase: SoundPhrase
        let takes: [Take]
        private var originals: [URL: Stereo] = [:]
        private var tuned: [URL: [Double: Stereo]] = [:]
        private var remainingCache = Int(24 * Stereo.rate)

        init(phrase: SoundPhrase, takes: [Take]) {
            self.phrase = phrase
            self.takes = takes
        }

        mutating func render(_ note: Note, limit: Int) throws -> RenderedNote {
            let take = try selectTake(for: note)
            let speed = pow(2, (note.pitch - take.pitch) / 12)
            let pre = Int((take.contact / speed * Stereo.rate).rounded())
            let wanted = note.frameCount(pre: pre, limit: limit)
            let audio = try transposed(take.url, speed: speed, wanted: wanted)
            return RenderedNote(audio: audio, pre: pre, count: min(wanted, audio.count))
        }

        private func selectTake(for note: Note) throws -> Take {
            guard let nearest = takes.min(by: { abs($0.pitch - note.pitch) < abs($1.pitch - note.pitch) }) else {
                throw phrase.pitchError(note.pitch, note: note.index + 1, sources: takes)
            }
            let root = nearest.pitch.rounded()
            let pool = takes.filter { $0.pitch.rounded() == root }
            let take = pool[Int(note.seed % UInt64(pool.count))]
            guard abs(note.pitch - take.pitch) <= 24 else {
                throw phrase.pitchError(note.pitch, note: note.index + 1, sources: takes)
            }
            return take
        }

        private mutating func transposed(_ url: URL, speed: Double, wanted: Int) throws -> Stereo {
            if let cached = tuned[url]?[speed] { return cached }
            let input = try originals[url] ?? phrase.load(url)
            originals[url] = input
            // Keep the converter's filter margin, skipping inaudible tails.
            let frames = Int(ceil(Double(wanted) * speed)) + 1024
            let whole = frames >= input.count || speed == 1
            let region = whole ? input : Stereo(l: Array(input.l.prefix(frames)), r: Array(input.r.prefix(frames)))
            let audio = try SoundPhrase.tune(region, by: speed, source: url)
            if whole && speed != 1 && audio.count <= remainingCache {
                tuned[url, default: [:]][speed] = audio
                remainingCache -= audio.count
            }
            return audio
        }
    }
}
