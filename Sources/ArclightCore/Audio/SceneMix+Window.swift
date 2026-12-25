import AVFoundation

extension SceneMix {
    static func windowStem(
        _ ref: AudioRef, clip: AudioClip, url: URL, from: Double, to: Double, isRef: Bool, gain: Double
    ) -> SceneMix.Stem? {
        var local = ref
        local.offset = clip.offset - from
        // Fades and ducking must run on the original clock across shot boundaries.
        local.fadeIn = nil
        local.fadeOut = nil
        local.duck = nil
        local.gain = 1
        let file: Stereo
        if clip.fileDuration > 180 {
            let first = max(from, clip.audibleStart)
            let count = Int(((min(to, clip.audibleEnd) - first) * Stereo.rate).rounded())
            guard count > 0, let input = try? AVAudioFile(forReading: url) else { return nil }
            var head = SourceWindow(), tail = SourceWindow()
            var slice = Stereo(count: count)
            for i in 0..<count {
                let t = first + Double(i) / Stereo.rate
                let p = clip.loopPosition(at: t)
                guard let sample = head.sample(input, at: p?.head ?? clip.filePosition(at: t)) else { return nil }
                slice.l[i] = sample.0 * (p?.headGain ?? 1)
                slice.r[i] = sample.1 * (p?.headGain ?? 1)
                if let p, let at = p.tail {
                    guard let overlap = tail.sample(input, at: at) else { return nil }
                    slice.l[i] += overlap.0 * p.tailGain
                    slice.r[i] += overlap.1 * p.tailGain
                }
            }
            file = slice
            local.offset = first - from
            local.trim = nil
            local.loop = nil
        } else {
            guard let decoded = try? Stereo.read(url) else { return nil }
            file = decoded
        }
        guard var stem = SceneMix.stem(local, file: file, duration: to - from, isRef: isRef, stemGain: gain)
        else { return nil }
        stem.ref = ref
        for i in stem.audio.l.indices {
            let amplitude = Float(clip.envelope(at: from + Double(stem.start + i) / Stereo.rate))
            stem.audio.l[i] *= amplitude
            stem.audio.r[i] *= amplitude
        }
        return stem
    }

    /// A loop seam can seek between distant parts of a long recording.
    /// Use independent page caches so the overlap never decodes the whole asset.
    private struct SourceWindow {
        var first = 0
        var pcm = Stereo(count: 0)

        mutating func sample(_ file: AVAudioFile, at seconds: Double) -> (Float, Float)? {
            let position = Int((seconds * Stereo.rate).rounded())
            if position < first || position >= first + pcm.count {
                let format = file.processingFormat
                file.framePosition = AVAudioFramePosition((seconds * format.sampleRate).rounded())
                guard
                    let buffer = AVAudioPCMBuffer(
                        pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 2)),
                    (try? file.read(into: buffer)) != nil, let chunk = try? Stereo.read(buffer, source: file.url),
                    chunk.count > 0
                else { return nil }
                first = position
                pcm = chunk
            }
            return (pcm.l[position - first], pcm.r[position - first])
        }
    }
}
