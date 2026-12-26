import Foundation

extension GestureMorph {
    /// Renders the dry transient lane, the beat-locked rub lane and the tuned harmony lane.
    /// `contact` is the source take's attack time in seconds.
    public static func render(source: Stereo, contact: Double, spec: Spec) throws -> Outputs {
        let timing = try timing(spec)
        let take = try Take(source: source, contact: contact, spec: spec)
        let total = Int((spec.duration * Stereo.rate).rounded())
        var transient = Stereo(count: total)
        var rub = Stereo(count: total)
        for (original, start) in zip(timing.active, timing.samples) {
            take.addAttack(at: start, to: &transient)
            take.addGrain(original: original, at: start, to: &rub)
        }
        let ring = try resonate(rub, spec: spec)
        var harmony = crossfade(rub, ring: ring, lambda: spec.lambda)
        let target = Float(pow(10, spec.peakDB / 20))
        finish(&transient, target: target)
        finish(&rub, target: target)
        finish(&harmony, target: target)
        return Outputs(transient: transient, rub: rub, harmony: harmony, timing: timing)
    }

    /// Prepare the transient and rub once. Each contact reads the same source
    /// and gets its own cursor seeded by its original index, even after omission.
    private struct Take {
        let source: Stereo
        let contactSample: Int
        let transientLength: Int
        let attackFade: Int
        let body: Stereo
        let grainLength: Int
        let scatter: Double
        let seed: UInt64

        init(source: Stereo, contact: Double, spec: Spec) throws {
            let rate = Stereo.rate
            guard source.count >= 16, source.l.count == source.r.count else {
                throw ModelError.invalid("Source take is too short.")
            }
            guard contact.isFinite, contact >= 0 else {
                throw ModelError.invalid("contact must be seconds >= 0 in the take.")
            }
            guard let sample = Int(exactly: (contact * rate).rounded()), sample < source.count else {
                throw ModelError.invalid("Contact falls outside the source take.")
            }
            guard source.peak > 0.00001 else { throw ModelError.invalid("Source take is silent.") }
            self.source = source
            contactSample = sample
            seed = spec.seed
            transientLength = max(1, Int((spec.keepTransientMs / 1000 * rate).rounded()))
            attackFade = min(transientLength / 4, min(Int(0.004 * rate), 192))
            scatter = spec.scatterCents[0] + (spec.scatterCents[1] - spec.scatterCents[0]) * spec.lambda

            // Very short clicks have no rub after the transient. Use the attack instead.
            var start = sample + transientLength
            var end = min(source.count, start + max(1, Int((spec.rubMs / 1000 * rate).rounded())))
            if end - start < 16 || !source.l[start..<end].contains(where: { abs($0) >= 0.000001 }) {
                start = sample
                end = min(source.count, sample + max(transientLength, 16))
            }
            guard end - start >= 2 else { throw ModelError.invalid("The take has no rub body after its transient.") }
            body = source.slice(start..<end)
            grainLength = max(2, min(end - start, max(48, Int(0.08 * rate))))
        }

        func addAttack(at start: Int, to transient: inout Stereo) {
            let count = min(transientLength, transient.count - start, source.count - contactSample)
            for j in 0..<count {
                let src = contactSample + j
                var gain: Float = 1
                if attackFade > 0, j >= transientLength - attackFade {
                    gain = Float(transientLength - 1 - j) / Float(attackFade)
                }
                transient.l[start + j] += source.l[src] * gain
                transient.r[start + j] += source.r[src] * gain
            }
        }

        func addGrain(original: Int, at start: Int, to rub: inout Stereo) {
            let rate = Stereo.rate
            var rng = SoundSynth.SplitMix(seed: seed &+ UInt64(original + 1) &* 0x9E37_79B9_7F4A_7C15)
            let cents = scatter * rng.noise()
            let speed = pow(2, cents / 1200)
            let maxOrigin = max(0, body.count - grainLength)
            let originOffset = min(maxOrigin, Int(rng.unit() * Double(maxOrigin + 1)))
            var segmentL = body.l, segmentR = body.r
            if speed > 1.0005 {
                let cutoff = 0.45 * rate / speed
                segmentL = lowpass(segmentL, cutoff: cutoff)
                segmentR = lowpass(segmentR, cutoff: cutoff)
            }
            let outLength = max(1, Int((Double(grainLength) / speed).rounded()))
            let rise = min(outLength / 4, Int(0.003 * rate))
            let fall = min(outLength / 2, Int(0.018 * rate))
            for j in 0..<min(outLength, rub.count - start) {
                let dest = start + j
                let pos = Double(j) * speed
                let index = originOffset + Int(pos)
                guard index < segmentL.count else { break }
                let next = min(segmentL.count - 1, index + 1)
                let frac = Float(pos - pos.rounded(.down))
                let sl = (1 - frac) * segmentL[index] + frac * segmentL[next]
                let sr = (1 - frac) * segmentR[index] + frac * segmentR[next]
                var envelope: Float = 1
                if rise > 0, j < rise { envelope = min(envelope, Float(j + 1) / Float(rise + 1)) }
                if fall > 0, j >= outLength - fall {
                    envelope = min(envelope, Float(outLength - 1 - j) / Float(fall + 1))
                }
                rub.l[dest] += sl * envelope
                rub.r[dest] += sr * envelope
            }
        }
    }

    /// Tune one two-pole resonator per unique note. Equal energy per mode
    /// keeps the upper voices audible across changes in voicing.
    private static func resonate(_ rub: Stereo, spec: Spec) throws -> Stereo {
        let rate = Stereo.rate, total = rub.count
        let excitationRMS = rms(rub)
        guard excitationRMS > 0.000001 else {
            throw ModelError.invalid("Silent morph: the rub body produced no excitation.")
        }
        let modes = Array(Set(spec.midi)).sorted()
        let pole = pow(10.0, -3.0 / (spec.t60 * rate))
        let pole2 = pole * pole
        let input = 1 - pole
        let modeTarget = excitationRMS / Double(modes.count).squareRoot()
        var ring = Stereo(count: total)
        var modeL = [Double](repeating: 0, count: total)
        var modeR = [Double](repeating: 0, count: total)
        for note in modes {
            let hz = SoundSynth.frequency(midi: note)
            let coefficient = 2 * pole * cos(2 * Double.pi * hz / rate)
            var y1L = 0.0, y2L = 0.0, y1R = 0.0, y2R = 0.0
            var energy = 0.0
            for i in 0..<total {
                let yl = input * Double(rub.l[i]) + coefficient * y1L - pole2 * y2L
                y2L = y1L
                y1L = yl
                modeL[i] = yl
                let yr = input * Double(rub.r[i]) + coefficient * y1R - pole2 * y2R
                y2R = y1R
                y1R = yr
                modeR[i] = yr
                energy += yl * yl + yr * yr
            }
            let modeRMS = (energy / Double(2 * total)).squareRoot()
            let gain = modeRMS > 1e-12 ? modeTarget / modeRMS : 0
            for i in 0..<total {
                let l = modeL[i] * gain
                let r = modeR[i] * gain
                guard l.isFinite, r.isFinite else { continue }
                ring.l[i] += Float(l)
                ring.r[i] += Float(r)
            }
        }
        let bankRMS = rms(ring)
        if bankRMS > 1e-12 { ring.applyGain(Float(excitationRMS / bankRMS)) }
        return ring
    }

    private static func crossfade(_ rub: Stereo, ring: Stereo, lambda: Double) -> Stereo {
        let diffuseWeight = Float(cos(.pi * lambda / 2))
        let ringWeight = Float(sin(.pi * lambda / 2))
        var harmony = Stereo(count: rub.count)
        for i in 0..<rub.count {
            harmony.l[i] = diffuseWeight * rub.l[i] + ringWeight * ring.l[i]
            harmony.r[i] = diffuseWeight * rub.r[i] + ringWeight * ring.r[i]
        }
        // Correlated peaks can exceed either component. Keep the sum near the larger peak.
        let bound = max(rub.peak, ring.peak) * 1.05
        let sumPeak = harmony.peak
        if bound > 0.000001, sumPeak > bound { harmony.applyGain(bound / sumPeak) }
        return harmony
    }

    private static func finish(_ lane: inout Stereo, target: Float) {
        let endFade = min(lane.count / 4, Int(0.01 * Stereo.rate))
        if endFade > 1 {
            for i in 0..<endFade {
                let g = Float(0.5 + 0.5 * cos(.pi * Double(i + 1) / Double(endFade)))
                let at = lane.count - 1 - i
                lane.l[at] *= g
                lane.r[at] *= g
            }
        }
        let maximum = lane.peak
        if maximum > 0.000001, maximum.isFinite { lane.applyGain(target / maximum) }
    }

    private static func lowpass(_ x: [Float], cutoff: Double) -> [Float] {
        let alpha = Float(1 - exp(-2 * Double.pi * min(max(cutoff, 200), Stereo.rate * 0.45) / Stereo.rate))
        var first: Float = 0
        var second: Float = 0
        var out = [Float](repeating: 0, count: x.count)
        for i in 0..<x.count {
            first += alpha * (x[i] - first)
            second += alpha * (first - second)
            out[i] = second
        }
        return out
    }

    private static func rms(_ input: Stereo) -> Double {
        var sum = 0.0
        for i in 0..<input.count {
            let l = Double(input.l[i]), r = Double(input.r[i])
            sum += l * l + r * r
        }
        return (sum / Double(2 * input.count)).squareRoot()
    }
}
