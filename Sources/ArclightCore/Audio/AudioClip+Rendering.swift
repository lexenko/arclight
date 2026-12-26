import Foundation

extension AudioClip {
    /// Round both ends on the scene clock. Rounding the duration separately
    /// can duplicate a sample at fractional frame rates.
    var audibleSamples: Range<Int>? {
        let start = Int((audibleStart * Stereo.rate).rounded())
        let end = Int((audibleEnd * Stereo.rate).rounded())
        return end > start ? start..<end : nil
    }

    /// A scene captures a stem, while a project adds samples straight into
    /// the export buffer. Both use the same loop seam, envelope and pan.
    @discardableResult
    func renderSamples(
        _ file: Stereo, in range: Range<Int>, stemGain: Double = 1,
        write: (_ frame: Int, _ left: Float, _ right: Float) -> Void
    ) -> Bool {
        let pan = panGains
        let applyStem = abs(stemGain - 1) > 1e-9
        let factor = Float(stemGain)
        func emit(_ frame: Int, _ left: Float, _ right: Float) {
            let gain = Float(envelope(at: Double(frame) / Stereo.rate))
            let l = left * gain * Float(pan.l)
            let r = right * gain * Float(pan.r)
            write(frame, applyStem ? l * factor : l, applyStem ? r * factor : r)
        }
        if isLooped {
            let trimSamples = max(0, min(file.count, Int((trim * Stereo.rate).rounded())))
            guard file.count > trimSamples else { return false }
            let fadeSamples = Int((effectiveLoopFade * Stereo.rate).rounded())
            let first = max(0, Int(((audibleStart - offset) * Stereo.rate).rounded()))
            for (i, frame) in range.enumerated() {
                let sample = Self.sampleLooped(
                    file, trimSamples: trimSamples, sampleIndex: first + i, fadeSamples: fadeSamples)
                emit(frame, sample.l, sample.r)
            }
        } else {
            let first = Int((filePosition(at: audibleStart) * Stereo.rate).rounded())
            for (i, frame) in range.enumerated() {
                let j = first + i
                guard file.l.indices.contains(j) else { continue }
                emit(frame, file.l[j], file.r[j])
            }
        }
        return true
    }
}
