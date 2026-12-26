import Foundation

extension SoundSynth {
    struct RenderContext {
        let duration: Double
        let sr: Double
        let n: Int
        let k: Double
        var rng: SplitMix
        var out: [Float]

        init(duration: Double, sr: Double, pitch: Double, seed: UInt64) {
            self.duration = duration
            self.sr = sr
            self.n = Int(duration * sr)
            self.k = pow(2, pitch / 12)
            self.rng = SplitMix(seed: seed)
            self.out = [Float](repeating: 0, count: n)
        }

        func t(_ i: Int) -> Double { Double(i) / sr }
        func u(_ i: Int) -> Double { Double(i) / Double(max(1, n - 1)) }

        // Small seed-driven timbre variation so repeated cues are not bit-identical while a
        // given seed still renders deterministically. Magnitudes stay subtle to keep each
        // preset's spectral character.
        mutating func variation() -> Variation { Variation(&rng) }
    }

    struct Variation {
        let detune: Double
        let decay: Double
        let tilt: Double
        init(_ rng: inout SoundSynth.SplitMix) {
            detune = pow(2, (rng.unit() * 2 - 1) * 0.08 / 12)
            decay = 1 + (rng.unit() * 2 - 1) * 0.08
            tilt = rng.unit() * 2 - 1
        }
    }

    static func renderPreset(_ p: Preset, into c: inout RenderContext) {
        switch p {
        case .rotor: renderRotor(into: &c)
        case .drag: renderDrag(into: &c)
        case .whoosh, .swipe: renderSweep(swipe: p == .swipe, into: &c)
        case .riser: renderRiser(into: &c)
        case .reverse: renderReverse(into: &c)
        case .impact, .boom, .hit: renderImpact(p, into: &c)
        case .pop: renderPop(into: &c)
        case .click, .tick: renderClick(tick: p == .tick, into: &c)
        case .blip, .beep: renderBlipBeep(blip: p == .blip, into: &c)
        case .bell, .ding, .chime, .sparkle: renderChime(p, into: &c)
        case .success, .error: renderDualNote(success: p == .success, into: &c)
        case .glitch: renderGlitch(into: &c)
        case .typing: renderTyping(into: &c)
        case .drop: renderDrop(into: &c)
        case .bloop: renderBloop(into: &c)
        case .sub: renderSub(into: &c)
        case .pad: renderPad(into: &c)
        case .swell: renderSwell(into: &c)
        case .vacuum: renderVacuum(into: &c)
        case .tension: renderTension(into: &c)
        case .horizon: renderHorizon(into: &c)
        case .heartbeat: renderHeartbeat(into: &c)
        case .braam: renderBraam(into: &c)
        case .chalk, .slate: renderStroke(chalk: p == .chalk, into: &c)
        case .breath: renderBreath(into: &c)
        case .bowl: renderBowl(into: &c)
        case .wind: renderWind(into: &c)
        case .rain: renderRain(into: &c)
        case .night: renderNight(into: &c)
        case .clockwork: renderClockwork(into: &c)
        case .thunder: renderThunder(into: &c)
        }
    }
}
