import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct GestureMorphTests {
    func source(contact: Double = 0.08, seconds: Double = 0.5, seed: UInt64 = 7) -> Stereo {
        let rate = Stereo.rate
        let count = Int(seconds * rate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var rng = SoundSynth.SplitMix(seed: seed)
        for i in 0..<count {
            let v = Float(rng.noise() * 0.015)
            l[i] = v
            r[i] = v
        }
        let start = Int((contact * rate).rounded())
        let attack = Int(0.024 * rate)
        for j in 0..<attack where start + j < count {
            let env = Float(exp(-Double(j) / (0.006 * rate)))
            let tone = Float(sin(2 * .pi * 1800 * Double(j) / rate))
            let v = (j == 0 ? 0.9 : 0) + 0.55 * env * tone
            l[start + j] += v
            r[start + j] += v * 0.9
        }
        let rub = Int(0.3 * rate)
        for j in 0..<rub where start + attack + j < count {
            let env = Float(0.12 + 0.18 * exp(-Double(j) / (0.12 * rate)))
            l[start + attack + j] += Float(rng.noise()) * env
            r[start + attack + j] += Float(rng.noise()) * env
        }
        return Stereo(l: l, r: r)
    }

    private func energy(_ x: [Float], _ range: Range<Int>) -> Double {
        let safe = range.clamped(to: 0..<x.count)
        var sum = 0.0
        for i in safe {
            let v = Double(x[i])
            sum += v * v
        }
        return sum
    }

    /// Fraction of total energy within ±halfBandHz DFT bins of the exact target chord frequencies.
    private func tonalFraction(_ audio: Stereo, midi: [Double], halfBand: Double = 12) -> Double {
        let raw = audio.mono
        let factor = 8
        let n = raw.count / factor
        var x = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for j in 0..<factor { sum += Double(raw[i * factor + j]) }
            x[i] = sum / Double(factor)
        }
        let sampleRate = Stereo.rate / Double(factor)
        let binHz = sampleRate / Double(n)
        var sumSquares = 0.0
        for v in x { sumSquares += v * v }
        guard sumSquares > 0 else { return 0 }
        var tonal = 0.0
        for note in Set(midi) {
            let hz = 440 * pow(2, (note - 69) / 12)
            let lo = max(1, Int(((hz - halfBand) / binHz).rounded(.up)))
            let hi = max(lo, Int(((hz + halfBand) / binHz).rounded(.down)))
            for k in lo...hi {
                let w = 2 * Double.pi * Double(k) / Double(n)
                let cw = cos(w)
                let sw = sin(w)
                var wr = 1.0
                var wi = 0.0
                var re = 0.0
                var im = 0.0
                for v in x {
                    re += v * wr
                    im += v * wi
                    let next = wr * cw - wi * sw
                    wi = wr * sw + wi * cw
                    wr = next
                }
                tonal += re * re + im * im
            }
        }
        return tonal / (Double(n) * sumSquares)
    }

    @Test func transientTimingStaysWithinOneSampleAcrossInterpolation() throws {
        let input = source()
        let contacts = [0.2, 0.5, 0.8]
        let beats = [0.25, 0.55, 0.85]
        let midi = [57.0, 60, 64]
        let rate = Stereo.rate
        for lambda in [0.0, 0.5, 1.0] {
            let spec = GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: lambda, midi: midi, keepTransientMs: 24, duration: 1.4)
            let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
            let transientLength = Int(0.024 * rate)
            let expected = contacts.indices.map {
                Int((((1 - lambda) * contacts[$0] + lambda * beats[$0]) * rate).rounded())
            }
            #expect(out.timing.samples == expected)
            for (k, sample) in expected.enumerated() {
                // First nonzero sample of the dry transient is the contact itself.
                let onset = out.transient.l.firstIndex(where: { abs($0) > 0.01 })
                if k == 0 {
                    let found = try #require(onset)
                    #expect(abs(found - sample) <= 1, "lambda \(lambda): onset \(found) vs \(sample)")
                }
                let local = (sample - 8)..<(sample + 2)
                #expect(energy(out.transient.l, local) > 0.1, "transient exists at beat \(k + 1)")
                let tail = (sample + 14)..<(sample + transientLength - 1)
                #expect(energy(out.transient.l, tail) > 0.001, "dry attack kept for keepTransientMs")
                let after = (sample + transientLength + 2)..<(sample + transientLength + 200)
                #expect(energy(out.transient.l, after) == 0, "transient lane stops at keepTransientMs")
                if k + 1 < expected.count {
                    let gap = (sample + transientLength + 2)..<(expected[k + 1] - 2)
                    #expect(energy(out.transient.l, gap) == 0, "no transient fill between contacts")
                }
            }
            // Dry transient preserves the source attack shape (left and right channels separately).
            let first = expected[0]
            let attack = Int(0.024 * rate)
            var dotL = 0.0, dotR = 0.0, srcL = 0.0, srcR = 0.0, outL = 0.0, outR = 0.0
            let contactSample = Int((0.08 * rate).rounded())
            for j in 0..<(attack - 20) {
                let a = Double(input.l[contactSample + j]), b = Double(out.transient.l[first + j])
                dotL += a * b
                srcL += a * a
                outL += b * b
                let c = Double(input.r[contactSample + j]), d = Double(out.transient.r[first + j])
                dotR += c * d
                srcR += c * c
                outR += d * d
            }
            #expect(dotL / (srcL * outL).squareRoot() > 0.999)
            #expect(dotR / (srcR * outR).squareRoot() > 0.999)
        }
    }

    @Test func lockedContactsStayFreeAndCrossedCurvesAreRejected() throws {
        let spec = GestureMorph.Spec(
            contacts: [0.2, 0.5, 0.8], beats: [0.3, 0.6, 0.9], lambda: 1, lock: [1], midi: [60], duration: 1.2)
        let timing = try GestureMorph.timing(spec)
        #expect(timing.times == [0.3, 0.5, 0.9])
        let crossing = GestureMorph.Spec(
            contacts: [0.2, 0.5], beats: [0.6, 0.7], lambda: 1, lock: [1], midi: [60], duration: 1.2)
        #expect(throws: (any Error).self) { try GestureMorph.timing(crossing) }
    }

    @Test func omittedBeatLeavesACleanGap() throws {
        let input = source()
        let contacts = [0.15, 0.4, 0.65, 0.9, 1.15, 1.4]
        let beats = [0.2, 0.45, 0.7, 0.95, 1.2, 1.45]
        let spec = GestureMorph.Spec(
            contacts: contacts, beats: beats, lambda: 0.5, omitBeat: 3, midi: [57, 60, 64, 67], duration: 1.9)
        let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
        let rate = Stereo.rate
        let omitted = try #require(out.timing.omittedTime)
        #expect(abs(omitted - 0.675) < 1e-9)
        #expect(out.timing.active == [0, 1, 3, 4, 5])
        #expect(out.timing.times.count == 5)
        let omittedSample = Int((omitted * rate).rounded())
        let nextSample = Int((0.925 * rate).rounded())
        let previousSample = Int((0.425 * rate).rounded())
        // No dry transient around the missing beat.
        #expect(energy(out.transient.l, (omittedSample - 12)..<(omittedSample + 1200)) == 0)
        // No rub onset between the omitted beat and the next one.
        #expect(energy(out.rub.l, (omittedSample - 4)..<(nextSample - 2)) == 0)
        // Neighbouring beats still sound, and harmony rings from the previous beat.
        #expect(energy(out.transient.l, (previousSample - 8)..<(previousSample + 2)) > 0.1)
        #expect(energy(out.transient.l, (nextSample - 8)..<(nextSample + 2)) > 0.1)
        #expect(energy(out.rub.l, (nextSample + 20)..<(nextSample + 600)) > 0.001)
        #expect(energy(out.harmony.l, omittedSample..<(omittedSample + 2000)) > 0.0001)
        // Omitting the first beat shifts the active list and leaves the opening clean.
        let first = GestureMorph.Spec(
            contacts: contacts, beats: beats, lambda: 0, omitBeat: 1, midi: [60], duration: 1.9)
        let firstOut = try GestureMorph.render(source: input, contact: 0.08, spec: first)
        #expect(firstOut.timing.active.first == 1)
        #expect(energy(firstOut.transient.l, 0..<Int((0.15 * rate).rounded() - 4)) == 0)
    }

    @Test func lambdaMorphsDiffuseNoiseIntoResonantChordTones() throws {
        let input = source()
        let contacts = [0.15, 0.35, 0.55, 0.75, 0.95, 1.15, 1.35, 1.55]
        let beats = [0.2, 0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.6]
        let midi = [57.0, 60, 64, 67]
        var fractions: [Double] = []
        for lambda in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let spec = GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: lambda, midi: midi, t60: 0.9, duration: 2.0)
            let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
            #expect(out.harmony.count == out.rub.count && out.rub.count == out.transient.count)
            #expect(out.harmony.l.allSatisfy(\.isFinite) && out.harmony.r.allSatisfy(\.isFinite))
            #expect(out.harmony.peak > 0.05 && out.harmony.peak <= Float(pow(10, -5.9 / 20)))
            fractions.append(tonalFraction(out.harmony, midi: midi))
        }
        #expect(fractions[0] < 0.05, "free/diffuse end is broadband noise: \(fractions[0])")
        #expect(fractions[4] > 0.25, "beat-locked/ringing end is focused on the chord: \(fractions[4])")
        #expect(fractions[2] > fractions[0] + 0.05 && fractions[2] < fractions[4] - 0.05)
        for i in 1..<fractions.count {
            #expect(fractions[i] > fractions[i - 1] - 0.01, "smooth increase \(fractions)")
            #expect(fractions[i] - fractions[i - 1] < 0.25, "no jump \(fractions)")
        }
        // At λ=0 harmony equals the diffuse rub excitation; at λ=1 it abandons it.
        let free = try GestureMorph.render(
            source: input, contact: 0.08,
            spec: GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: 0, midi: midi, t60: 0.9, duration: 2.0))
        #expect(tonalFraction(free.rub, midi: midi) < 0.05)
        // Each chord tone is present in the ringing end.
        let ring = try GestureMorph.render(
            source: input, contact: 0.08,
            spec: GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: 1, midi: midi, t60: 0.9, duration: 2.0))
        for note in midi {
            let single = tonalFraction(ring.harmony, midi: [note])
            #expect(single > 0.02, "mode \(note) present: \(single)")
        }
    }

    @Test func determinismSeedsAndMalformedSpecs() throws {
        let input = source()
        let base = GestureMorph.Spec(
            contacts: [0.2, 0.5], beats: [0.25, 0.55], lambda: 0.6, midi: [60, 64], duration: 1.0, seed: 3)
        let a = try GestureMorph.render(source: input, contact: 0.08, spec: base)
        let b = try GestureMorph.render(source: input, contact: 0.08, spec: base)
        #expect(a == b)
        var other = base
        other.seed = 4
        let c = try GestureMorph.render(source: input, contact: 0.08, spec: other)
        #expect(c.rub != a.rub)
        let bad: [GestureMorph.Spec] = [
            GestureMorph.Spec(contacts: [0.2, 0.5], beats: [0.3], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.5, 0.2], beats: [0.6, 0.7], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2, 0.5], beats: [0.3, 0.3], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lambda: 1.5, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lambda: .nan, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], omitBeat: 2, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [140], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lock: [2], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], keepTransientMs: 0, duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], t60: 20, duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], duration: 0.1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], omitBeat: 1, midi: [60], duration: 1),
        ]
        for spec in bad {
            #expect(throws: (any Error).self) { try GestureMorph.render(source: input, contact: 0.08, spec: spec) }
        }
        #expect(throws: (any Error).self) {
            try GestureMorph.render(
                source: input, contact: 2.0,
                spec: GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], duration: 1))
        }
        #expect(throws: (any Error).self) {
            try GestureMorph.render(
                source: Stereo(count: 4800), contact: 0.02,
                spec: GestureMorph.Spec(contacts: [0.02], beats: [0.03], midi: [60], duration: 0.5))
        }
    }
}
