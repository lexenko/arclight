import Accelerate
import Foundation
import Testing

@testable import ArclightCore

struct SoundSynthAcousticTests {
    private static let acoustic: [SoundSynth.Preset] = [
        .chalk, .slate, .breath, .bowl, .wind, .rain, .night, .clockwork, .thunder,
    ]
    private let rate = Int(SoundSynth.sampleRate)

    @Test(arguments: acoustic)
    func finiteNormalizedAndDeclicked(_ preset: SoundSynth.Preset) {
        for (duration, pitch, soft, seed) in [
            (0.01, -24.0, 1.0, UInt64.min), (0.18, 24.0, 0.0, UInt64.max), (2.35, -3.0, 0.4, 8),
        ] {
            let s = SoundSynth.render(preset, duration: duration, pitch: pitch, seed: seed, soft: soft)
            #expect(s.count == Int(duration * SoundSynth.sampleRate))
            #expect(s.allSatisfy { $0.isFinite })
            #expect(abs(vDSP.maximumMagnitude(s) - 0.89) < 0.0001)
            #expect(vDSP.rootMeanSquare(s) > 0.005)
            #expect(s.first == 0 && s.last == 0)
        }
    }

    @Test(arguments: acoustic)
    func repeatableWithSeedAndResponsiveToControls(_ preset: SoundSynth.Preset) {
        let dry = SoundSynth.render(preset, duration: 0.7, seed: 17)
        let repeatable = dry == SoundSynth.render(preset, duration: 0.7, seed: 17)
        let varies = dry != SoundSynth.render(preset, duration: 0.7, seed: 18)
        #expect(repeatable && varies)
        let raised = SoundSynth.render(preset, duration: 0.7, pitch: 12, seed: 17)
        let soft = SoundSynth.render(preset, duration: 0.7, seed: 17, soft: 1)
        let center = AudioDescriptors.spectrum(dry).centroid
        #expect(AudioDescriptors.spectrum(raised).centroid > 1.25 * center)
        #expect(AudioDescriptors.spectrum(soft).centroid < center)
    }

    @Test(arguments: [SoundSynth.Preset.wind, .rain, .night])
    func longBedsRemainContinuous(_ preset: SoundSynth.Preset) {
        let s = SoundSynth.render(preset, duration: 30, seed: 372)
        #expect(s.count == 30 * rate)
        #expect(s.allSatisfy { $0.isFinite })
        for start in stride(from: 0, to: s.count, by: rate) {
            #expect(vDSP.rootMeanSquare(s[start..<(start + rate)]) > 0.01)
        }
        #expect(vDSP.rootMeanSquare(s.prefix(rate / 50)) < 0.01)
        #expect(vDSP.rootMeanSquare(s.suffix(rate / 50)) < 0.01)
    }

    @Test(arguments: [UInt64(1), 27, 193])
    func spectralSeparation(_ seed: UInt64) {
        let order: [SoundSynth.Preset] = [.night, .bowl, .wind, .rain, .chalk]
        let centers = order.map { AudioDescriptors.spectrum(SoundSynth.render($0, duration: 2, seed: seed)).centroid }
        for (dark, bright) in zip(centers, centers.dropFirst()) {
            #expect(bright > dark * 1.35, "centroids in Hz: \(centers)")
        }
        #expect(centers[0] < 180 && centers[4] > 2800)
    }

    // Reproduce the bass probe: Hann window at 0.25–1.25 s, zero padded for the FFT.
    // Ignore the initial crack of a boom and measure the body that remains on small speakers.
    private func bassSpectrum(_ s: [Float]) throws -> (above180DB: Double, below80: Double) {
        let count = 65536
        let window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: rate, isHalfWindow: false)
        let body = Array(s[(rate / 4)..<(rate / 4 + rate)])
        let signal = vDSP.multiply(body, window) + [Float](repeating: 0, count: count - rate)
        let dft = try vDSP.DiscreteFourierTransform(
            previous: nil, count: count, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        let (re, im) = dft.transform(real: signal, imaginary: [Float](repeating: 0, count: count))
        let power = (0..<(count / 2)).map { i in Double(re[i] * re[i] + im[i] * im[i]) }
        let total = power.reduce(0, +)
        let high = Int(ceil(180 * Double(count) / SoundSynth.sampleRate))
        let low = Int(ceil(80 * Double(count) / SoundSynth.sampleRate))
        return (10 * log10(power[high...].reduce(0, +) / total), power[..<low].reduce(0, +) / total)
    }

    @Test func bassTranslatesWithoutLosingItsFundamental() throws {
        for preset in [SoundSynth.Preset.sub, .boom, .heartbeat] {
            for pitch in [0.0, -12] {
                let s = SoundSynth.render(preset, duration: 4, pitch: pitch, seed: 1)
                let bands = try bassSpectrum(s)
                #expect((-25 ... -15).contains(bands.above180DB), "\(preset) at \(pitch) semitones")
                #expect(bands.below80 > 0.8)
            }
        }
        let brass = try bassSpectrum(SoundSynth.render(.braam, duration: 4))
        #expect((-6 ... -3).contains(brass.above180DB))
        #expect(brass.below80 > 0.2)
    }

    // Detect attacks in the rendered signal with a short refractory period to
    // count the ringing case or an oscillating pulse tail only once.
    private func attacks(_ s: [Float]) -> [Int] {
        let frame = rate / 100
        var hits: [Int] = []
        for start in stride(from: 0, through: s.count - frame, by: frame) {
            guard start - (hits.last ?? -rate) >= rate / 5 else { continue }
            if vDSP.rootMeanSquare(s[start..<(start + frame)]) > 0.1 {
                hits.append(start)
            }
        }
        return hits
    }

    @Test func heartbeatKeepsPairsAndClockAlternates() {
        for (duration, pairs) in [(0.8, 1), (1.5, 1), (2.4, 2), (6.0, 5)] {
            let beats = attacks(SoundSynth.render(.heartbeat, duration: duration))
            #expect(beats.count == pairs * 2)
            for (i, hit) in beats.enumerated() {
                let expected = Double(i / 2) * 1.2 + (i.isMultiple(of: 2) ? 0.06 : 0.34)
                #expect(abs(Double(hit) / SoundSynth.sampleRate - expected) < 0.02)
            }
        }
        for duration in [1, 3, 6] {
            let clock = SoundSynth.render(.clockwork, duration: Double(duration))
            let ticks = attacks(clock)
            #expect(ticks.count == 2 * duration)
            var previous = 0.0
            for (i, hit) in ticks.enumerated() {
                #expect(hit == i * rate / 2)
                let center = AudioDescriptors.spectrum(Array(clock[hit..<(hit + 4096)])).centroid
                if !i.isMultiple(of: 2) { #expect(previous > center * 1.15) }
                previous = center
            }
        }
    }

    @Test func breathPausesAndBowlRingsAfterExcitation() {
        let breath = SoundSynth.render(.breath, duration: 2)
        let pause = vDSP.rootMeanSquare(breath[43200..<45120])
        #expect(pause < 0.01)
        #expect(vDSP.rootMeanSquare(breath[19200..<28800]) > 0.08)
        #expect(vDSP.rootMeanSquare(breath[52800..<62400]) > 0.08)
        let bowl = SoundSynth.render(.bowl, duration: 6)
        let ringing = vDSP.rootMeanSquare(bowl[(rate * 4)..<(rate * 5)])
        #expect(ringing > 0.03)
        #expect(ringing < vDSP.rootMeanSquare(bowl[rate..<(rate * 2)]) * 0.6)
    }
}
