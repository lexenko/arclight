import Foundation

extension SoundSyncMeasure {
    static func continuationBoundaries(_ stems: [SceneMix.Stem]) -> [Double] {
        let rate = Stereo.rate
        var out: [Double] = []
        for stem in stems {
            let clip = stem.clip
            let filePos = clip.filePosition(at: clip.audibleStart)
            guard filePos > 0.02 else { continue }
            let n = min(stem.audio.count, Int((0.02 * rate).rounded()))
            let firstN = min(stem.audio.count, max(1, Int((0.002 * rate).rounded())))
            guard n > 0, firstN > 0 else { continue }
            func rms(_ range: Range<Int>) -> Double {
                var e = 0.0
                for i in range { e += Double(stem.audio.l[i] * stem.audio.l[i] + stem.audio.r[i] * stem.audio.r[i]) }
                return (e / Double(range.count * 2)).squareRoot()
            }
            let head = rms(0..<firstN)
            var peak = 0.0
            var offset = 0
            while offset < n {
                let end = min(n, offset + max(1, Int((0.001 * rate).rounded())))
                peak = max(peak, rms(offset..<end))
                offset = end
            }
            guard peak > 0, head >= peak * 0.35 else { continue }
            out.append(Double(stem.start) / rate)
        }
        return out
    }

    /// Detect sharp transient attacks in rendered isolated audio. Frames are 1 ms;
    /// a candidate needs a clear rise over the preceding 20 ms and must reach its
    /// local peak within 40 ms. Slowly fading sounds do not count as attacks.
    public static func detectAttacks(
        in audio: Stereo, baseTime: Double = 0, suppressedStarts: [Double] = []
    ) -> [Double] {
        let rate = Stereo.rate
        let hop = Int(rate / 1000)
        guard hop > 0, audio.count >= hop else { return [] }
        let frames = audio.count / hop
        var rms = [Double](repeating: 0, count: frames)
        var prefix = [Double](repeating: 0, count: frames + 1)
        var globalPeak = 0.0
        for k in 0..<frames {
            let start = k * hop
            var energy = 0.0
            for i in start..<(start + hop) {
                let l = Double(audio.l[i]), r = Double(audio.r[i])
                energy += l * l + r * r
            }
            let value = (energy / Double(hop * 2)).squareRoot()
            rms[k] = value
            prefix[k + 1] = prefix[k] + value * value
            globalPeak = max(globalPeak, value)
        }
        guard globalPeak > 1e-5 else { return [] }
        let floor = max(globalPeak * 0.005, 1e-5)
        let minGapFrames = 50
        var attacks: [Double] = []
        var k = 0
        while k < frames {
            defer { k += 1 }
            guard rms[k] >= floor else { continue }
            let baseCount = min(20, k)
            let base = baseCount > 0 ? ((prefix[k] - prefix[k - baseCount]) / Double(baseCount)).squareRoot() : 0
            guard base < 1e-9 || rms[k] >= base * 2.5,
                let sample = onset(in: audio, frame: k, rms: rms, hop: hop, floor: floor, base: base)
            else { continue }
            let time = baseTime + Double(sample) / rate
            if !suppressedStarts.contains(where: { abs($0 - time) <= 0.003 }) { attacks.append(time) }
            // Even a suppressed continuation consumes the minimum attack spacing.
            k += minGapFrames - 1
        }
        return attacks
    }

    private static func onset(
        in audio: Stereo, frame: Int, rms: [Double], hop: Int, floor: Double, base: Double
    ) -> Int? {
        let look = min(rms.count, frame + 81)
        var peak = frame
        for index in (frame + 1)..<look where rms[index] > rms[peak] { peak = index }
        guard peak - frame <= 40,
            let cross = (frame...peak).first(where: { rms[$0] >= rms[peak] * 0.05 })
        else { return nil }
        let threshold = max(rms[peak] * 0.05, floor * 0.5, base * 1.5)
        let start = cross * hop
        return (start..<min(audio.count, start + hop)).first {
            Double(max(abs(audio.l[$0]), abs(audio.r[$0]))) >= threshold
        }
    }
}
