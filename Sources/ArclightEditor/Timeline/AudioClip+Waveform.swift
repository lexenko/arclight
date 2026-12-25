import ArclightCore
import Foundation

extension AudioClip {
    /// Approximate a timeline pixel using cached unsigned peaks. The two
    /// sides of a seam use the same source clocks and gains as the mixer.
    func waveformPeak(_ peaks: [Float], from: Double, to: Double) -> Float {
        let a = max(start, from), b = min(end, to)
        guard b > a, !peaks.isEmpty, fileDuration > 0 else { return 0 }
        let scale = Double(peaks.count) / fileDuration
        func index(_ t: Double) -> Int { min(peaks.count - 1, max(0, Int(t * scale))) }
        if !isLooped {
            return peaks[index(filePosition(at: a))...index(filePosition(at: b))].max() ?? 0
        }

        // At extreme zoom-out, two source lengths cover the initial attack
        // and a full steady-state cycle, regardless of the overlap duration.
        let span = min(b - a, 2 * (fileDuration - trim))
        guard span > 0 else { return 0 }
        let steps = max(1, Int(ceil(span * scale * 2)))
        var peak: Float = 0
        for i in 0..<steps {
            let t = a + (Double(i) + 0.5) * span / Double(steps)
            guard let p = loopPosition(at: t) else { continue }
            var amplitude = peaks[index(p.head)] * p.headGain
            if let tail = p.tail { amplitude += peaks[index(tail)] * p.tailGain }
            peak = max(peak, amplitude)
        }
        return peak
    }
}
