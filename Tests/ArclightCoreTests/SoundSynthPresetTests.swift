import Foundation
import Testing

@testable import ArclightCore

struct SoundSynthPresetTests {
    @Test func relatedSignalsKeepTheirIndividualDefaultsAndAttacks() {
        let signals: [(SoundSynth.Preset, Double)] = [(.bell, 2.2), (.ding, 1.2), (.chime, 2), (.sparkle, 1.2)]
        for (preset, duration) in signals {
            #expect(preset.defaultDuration == duration)
            let samples = SoundSynth.render(preset, duration: 0.1, seed: 42)
            let first = samples.prefix(96).map(abs).max() ?? 0
            let peak = samples.map(abs).max() ?? 0
            #expect(peak > 0.8 && peak < 0.9)
            if preset == .bell {
                #expect(first < peak * 0.25)
            } else {
                #expect(first > peak * 0.25)
            }
        }
    }

    @Test func seededStrikesRetainPitchAndLevelVariationAtTheBoundaries() {
        for pitch in [-24.0, 24] {
            let a = SoundSynth.render(.sparkle, duration: 0.31, pitch: pitch, seed: 28)
            let b = SoundSynth.render(.sparkle, duration: 0.31, pitch: pitch, seed: 28)
            let c = SoundSynth.render(.sparkle, duration: 0.31, pitch: pitch, seed: 29)
            #expect(a == b)
            #expect(a != c)
            #expect(a.allSatisfy { $0.isFinite })
        }
    }
}
