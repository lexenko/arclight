import Accelerate
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct SoundBeethovenTests {
    // MARK: - Helpers

    func writeStereo(_ s: Stereo, to url: URL) throws {
        try SceneMix.write(s, to: url)
    }

    func toneStereo(
        _ hz: Double, amp: Double, seconds: Double, offset: Double = 0,
        env: (Double) -> Double = { _ in 1 }
    ) -> Stereo {
        let n = Int((seconds * Stereo.rate).rounded())
        var l = [Float](repeating: 0, count: n)
        var r = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / Stereo.rate
            let v = Float(sin(2 * .pi * hz * (t + offset)) * amp * env(t))
            l[i] = v
            r[i] = v
        }
        return Stereo(l: l, r: r)
    }

    func fadeEnvelope(_ total: Double, fadeIn: Double = 0.01, fadeOut: Double = 0.01) -> (Double) -> Double {
        { t in
            let a = fadeIn > 0 ? min(1, t / fadeIn) : 1
            let b = fadeOut > 0 ? min(1, max(0, (total - t) / fadeOut)) : 1
            return min(a, b)
        }
    }

    /// Power ratio in dB between a high and low band over a sustained excerpt.
    func bandTilt(
        _ s: Stereo, from: Int, to: Int, low: ClosedRange<Double> = 80...500, high: ClosedRange<Double> = 1000...4500
    ) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b - a >= 4096 else { return 0 }
        let mono = Array(0..<(b - a)).map { 0.5 * (s.l[a + $0] + s.r[a + $0]) }
        let frame = 4096
        let hop = 2048
        let window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: frame)
        guard
            let dft = try? vDSP.DiscreteFourierTransform(
                previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return 0 }
        var lowPower = 0.0, highPower = 0.0
        let hz = Stereo.rate / Double(frame)
        var start = 0
        while start + frame <= mono.count {
            let seg = Array(mono[start..<(start + frame)])
            var re = [Float](repeating: 0, count: frame), im = [Float](repeating: 0, count: frame)
            dft.transform(
                inputReal: vDSP.multiply(seg, window), inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
            for bin in 1..<(frame / 2) {
                let f = Double(bin) * hz
                let p = Double(re[bin] * re[bin] + im[bin] * im[bin])
                if low.contains(f) { lowPower += p }
                if high.contains(f) { highPower += p }
            }
            start += hop
        }
        guard lowPower > 0, highPower > 0 else { return -120 }
        return 10 * log10(highPower / lowPower)
    }

    func rms(_ s: Stereo, from: Int, to: Int) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b > a else { return 0 }
        var sum = 0.0
        for i in a..<b {
            sum += Double(s.l[i]) * Double(s.l[i]) + Double(s.r[i]) * Double(s.r[i])
        }
        return (sum / Double((b - a) * 2)).squareRoot()
    }

    func peakDBFS(_ s: Stereo, from: Int, to: Int) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b > a else { return -120 }
        var peak: Float = 0
        for i in a..<b { peak = max(peak, max(abs(s.l[i]), abs(s.r[i]))) }
        return peak > 1e-7 ? 20 * log10(Double(peak)) : -120
    }

    // MARK: - 1. DSP fixes and expressive realism

    @Test func textureDynamicsApplyAndZeroPressureStaysSilent() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let source = toneStereo(440, amp: 0.5, seconds: 0.5)
        try AudioFiles.writeWAV(source.l, sampleRate: 48000, to: tmp)
        let curve: [[Double]] = [[0, 1], [0.9, 1], [1, 0], [1.4, 0], [1.5, 1], [2, 1]]
        let texture = SoundTexture(curve: curve, grain: 0.15, density: 60, peak: -12)
        func phrase(_ dynamics: [[Double]]?) -> SoundPhrase {
            SoundPhrase(
                sample: "probe.wav", slice: [0, 0, 0.5], notes: [], texture: texture, dynamics: dynamics)
        }
        // Invalid dynamics are rejected even on texture renders.
        #expect(throws: (any Error).self) { try phrase([[0, 1]]).render(resolvedSample: tmp, available: 3) }
        #expect(throws: (any Error).self) {
            try phrase([[1, 0.5], [0.5, 1]]).render(resolvedSample: tmp, available: 3)
        }
        let dry = try phrase(nil).render(resolvedSample: tmp, available: 3)
        let shaped = try phrase([[0, 1], [1.55, 1], [1.6, 0.25], [2, 0.25]]).render(resolvedSample: tmp, available: 3)
        #expect(dry.count == Int(2 * 48000))
        // The zero-pressure span 1.0–1.4s must be silent even with dynamics boosted.
        let from = Int(1.02 * 48000), to = Int(1.38 * 48000)
        #expect(peakDBFS(dry, from: from, to: to) < -90)
        #expect(peakDBFS(shaped, from: from, to: to) < -90)
        let boosted = try phrase([[0, 2], [2, 2]]).render(resolvedSample: tmp, available: 3)
        #expect(peakDBFS(boosted, from: from, to: to) < -90)
        // Dynamics now change the result; the last second is ~12 dB quieter than dry.
        let dryTail = peakDBFS(dry, from: Int(1.65 * 48000), to: Int(2.0 * 48000))
        let shapedTail = peakDBFS(shaped, from: Int(1.65 * 48000), to: Int(2.0 * 48000))
        #expect(abs((shapedTail - dryTail) - 20 * log10(0.25)) < 1.2, "tail \(dryTail) vs \(shapedTail)")
        #expect(dry != shaped)
        // The loud live region before the rest still exists.
        #expect(peakDBFS(dry, from: Int(0.2 * 48000), to: Int(0.8 * 48000)) > -20)
    }

    @Test func velocityShapesTimbreAtMatchedLoudnessAcrossSustainedVoices() throws {
        let from = Int(0.5 * 48000), to = Int(1.5 * 48000)
        for voice in SoundPhrase.SynthVoice.allCases {
            let quiet = try SoundPhrase(voice: voice.rawValue, notes: [[0, 57, -24, 2]]).render(available: 4)
            let loud = try SoundPhrase(voice: voice.rawValue, notes: [[0, 57, -12, 2]]).render(available: 4)
            // Level-match both excerpts before comparing spectral tilt.
            let quietRMS = rms(quiet, from: from, to: to), loudRMS = rms(loud, from: from, to: to)
            #expect(quietRMS > 0 && loudRMS > 0, "\(voice) RMS")
            let loudScale = Float(quietRMS / loudRMS)
            var matchedLoud = loud
            for i in 0..<matchedLoud.count {
                matchedLoud.l[i] *= loudScale
                matchedLoud.r[i] *= loudScale
            }
            let quietTilt = bandTilt(quiet, from: from, to: to)
            let loudTilt = bandTilt(matchedLoud, from: from, to: to)
            let delta = loudTilt - quietTilt
            #expect(delta >= 3.0, "\(voice) loud−quiet high/low tilt \(delta) dB")
        }
        // Optional effort override reaches the same timbre axis even at a fixed peak.
        let soft = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 0.1).render(available: 4)
        let hard = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 0.9).render(available: 4)
        let overrideDelta = bandTilt(hard, from: from, to: to) - bandTilt(soft, from: from, to: to)
        #expect(overrideDelta >= 4.0, "effort override tilt \(overrideDelta) dB")
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 1.5).render(available: 3)
        }
    }

    @Test func stableSeedingLeavesLaterEventsUnchangedAfterInsertion() throws {
        let base = try SoundPhrase(voice: "strings", notes: [[1.0, 57, -12, 1.0]]).render(available: 3)
        let inserted = try SoundPhrase(
            voice: "strings", notes: [[0.0, 64, -30, 0.05], [1.0, 57, -12, 1.0]]
        ).render(available: 3)
        let start = 48000, end = min(base.count, inserted.count, 2 * 48000)
        #expect(end - start == 48000)
        var maxDifference: Float = 0
        for i in start..<end {
            maxDifference = max(maxDifference, abs(base.l[i] - inserted.l[i]), abs(base.r[i] - inserted.r[i]))
        }
        #expect(maxDifference == 0, "later note was reseeded after insertion: diff \(maxDifference)")
        // Different phrase seeds and duplicate simultaneous events stay deterministic.
        let seeded = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 9).render(available: 3)
        let repeatRun = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 9).render(available: 3)
        let otherSeed = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 10).render(available: 3)
        #expect(seeded == repeatRun)
        #expect(seeded != otherSeed)
    }

    @Test func glideAndSmallSpeakerTranslationWorkOnSustainedVoices() throws {
        let plain = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 0.8], [0.8, 64, -12, 0.8]]).render(
            available: 3)
        let glide = try SoundPhrase(
            voice: "strings", notes: [[0, 57, -12, 0.8], [0.8, 64, -12, 0.8]], glideMs: 120
        ).render(available: 3)
        #expect(plain != glide)
        let legato = try SoundPhrase(
            voice: "brass", notes: [[0, 50, -12, 0.8], [0.75, 57, -12, 0.8]], legato: true
        ).render(available: 3)
        #expect(legato.peak > 0.05)
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], glideMs: 5000).render(available: 3)
        }
        // Small-speaker lane increases 160–350 Hz energy on a low voice.
        let low = try SoundPhrase(voice: "felt", notes: [[0, 36, -12, 2]]).render(available: 4)
        let small = try SoundPhrase(voice: "felt", notes: [[0, 36, -12, 2]], translate: "small").render(available: 4)
        func warmEnergy(_ s: Stereo) -> Double {
            let mono = s.mono
            let frame = 4096, hop = 2048
            let window = vDSP.window(
                ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
            let zeros = [Float](repeating: 0, count: frame)
            guard
                let dft = try? vDSP.DiscreteFourierTransform(
                    previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self
                )
            else { return 0 }
            var band = 0.0, total = 0.0
            let hz = Stereo.rate / Double(frame)
            var start = 0
            while start + frame <= mono.count {
                var re = [Float](repeating: 0, count: frame), im = [Float](repeating: 0, count: frame)
                dft.transform(
                    inputReal: vDSP.multiply(Array(mono[start..<(start + frame)]), window), inputImaginary: zeros,
                    outputReal: &re, outputImaginary: &im)
                for bin in 1..<(frame / 2) {
                    let f = Double(bin) * hz
                    let p = Double(re[bin] * re[bin] + im[bin] * im[bin])
                    total += p
                    if (160...350).contains(f) { band += p }
                }
                start += hop
            }
            return total > 0 ? band / total : 0
        }
        let sharePlain = warmEnergy(low), shareSmall = warmEnergy(small)
        #expect(shareSmall > sharePlain * 2, "warmth share \(sharePlain) -> \(shareSmall)")
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "felt", notes: [[0, 48, -12, 1]], translate: "huge").render(available: 2)
        }
    }
}
