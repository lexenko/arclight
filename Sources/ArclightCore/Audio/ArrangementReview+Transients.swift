import Accelerate
import Foundation

extension ArrangementReview {
    /// Compare repeated written contacts with simultaneous music, including music
    /// from imported WAVs. Whole-clip levels average away short, bright attacks.
    static func brightHits(_ stems: [SceneMix.Stem], music: [SceneMix.Stem], range: Range<Double>) -> Cue? {
        let frames = 3072  // 64 ms at the engine's 48 kHz
        guard var spectrum = HannSpectrum(frame: 1024) else { return nil }
        var best: Cue?
        var budget = 512
        for stem in stems where !stem.isReference && (stem.ref.role ?? "sfx") == "sfx" {
            guard budget >= 6 else { break }
            guard let part = Part(stem, range: range) else { continue }
            var over = [Double]()
            var checked = 0, previous = -Double.infinity
            for event in part.events {
                guard budget > 0 else { break }
                guard event.time - previous >= 0.064, event.time + 0.064 <= range.upperBound else { continue }
                previous = event.time
                budget -= 1
                let frame = Int((event.time * Stereo.rate).rounded())
                var score = Stereo(count: frames)
                for track in music { score.add(track.audio, at: track.start - frame) }
                guard vDSP.sumOfSquares(score.l) + vDSP.sumOfSquares(score.r) > Float(frames) * 0.000006 else {
                    continue
                }
                checked += 1
                var hit = Stereo(count: frames)
                hit.add(stem.audio, at: stem.start - frame)
                let power = presencePower(hit, spectrum: &spectrum)
                guard power >= 0.0000032, power >= 4 * presencePower(score, spectrum: &spectrum) else { continue }
                over.append(event.time)
            }
            guard over.count >= 6, over.count * 2 >= checked, over.count > (best?.times.count ?? 0),
                let first = over.first, let last = over.last, last - first >= 1.5
            else { continue }
            let text =
                "At \(over.count)/\(checked) measured hits over music, \(part.label) exceeds the score by ≥6 dB at 2–8 kHz (first 64 ms, before room and master, \(span(first, last))). Check what takes the lead."
            best = Cue(text: text, times: over, id: part.name)
        }
        return best
    }

    private static func presencePower(_ clip: Stereo, spectrum: inout HannSpectrum) -> Double {
        var total = 0.0
        // Use both channels. Include the onset at the center of the first window.
        for channel in [clip.l, clip.r] {
            for start in stride(from: -512, to: clip.count, by: 512) {
                spectrum.analyze(channel, start: start)
                for bin in 43...170 { total += Double(spectrum.power(at: bin)) }
            }
        }
        // Positive frequencies, two channels, half-overlapped Hann windows.
        return total / (0.75 * 1024 * Double(clip.count))
    }
}
