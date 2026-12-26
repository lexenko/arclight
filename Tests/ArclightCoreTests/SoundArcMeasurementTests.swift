import Testing

@testable import ArclightCore

struct SoundArcMeasurementTests {
    @Test func tiesInMaskingReportsPreferTheLowerFrequencyBand() {
        #expect(SoundArcCritic.dominantBands([1: 8, 2: 3, 0: 3]) == [1, 0])
        #expect(SoundArcCritic.dominantBands([0: 3, 2: 3, 1: 8]) == [1, 0])
        #expect(SoundArcCritic.dominantBands([4: 4, 2: 4, 3: 4]) == [2, 3])
    }

    @Test func musicToleratesOneSkippedWindowWhileMaskingRequiresAdjacentFrames() {
        let active: Set<Int> = [1, 2, 4, 5, 8, 10]
        #expect(SoundArcCritic.runs(count: 11, includes: active.contains) == [1...2, 4...5, 8...8, 10...10])
        #expect(SoundArcCritic.runs(count: 11, allowingGap: 1, includes: active.contains) == [1...5, 8...10])
    }

    @Test func shortSpectrumHasTheSamePowersAsOneZeroPaddedFrame() throws {
        let source = Stereo(l: [0.5, 0.75, -0.5, 0.25], r: [0.25, -0.5, 0.75, 0.5])
        let short = try #require(SoundArcCritic.Spectrum(source))
        let padded = try #require(SoundArcCritic.Spectrum(source.resized(to: SoundArcCritic.Spectrum.frame)))
        #expect(short.powers == padded.powers)
    }

    @Test func remoteWindowsProduceDiagnosticsWithoutOverflow() throws {
        var scene = Scene(id: "short", duration: 1)
        var ref = AudioRef(src: "clip.wav")
        ref.id = "lead"
        ref.role = "music"
        scene.sounds = [ref]
        let stem = try #require(SceneMix.stem(ref, file: Stereo(count: 48_000), duration: 1))
        let rendered = SceneMix.Rendered(stems: [stem], mix: stem.audio, missing: [])
        let arc = try SoundArc(json: [
            "required": [["from": 1e30, "to": 1e31]],
            "turns": [["from": 1e30, "to": 1e31]],
            "foreground": [["id": "lead", "from": 1e30, "to": 1e31]],
        ])
        let report = SoundArcCritic.evaluate(arc: arc, scene: scene, rendered: rendered)
        #expect(report.checked == 3)
        #expect(report.unavailable.count == 2)
        #expect(report.findings.first?.title == "required music lies outside the scene")
        #expect(report.findings.first?.culprits == ["lead"])
        #expect(report.text.contains("1e+30"))
    }

    @Test func clipsOnlyTheMeasuredPartOfAnOverhangingWindow() throws {
        let window = try #require(SoundArcCritic.Window(from: 0.25, to: 1e30, duration: 1, minimum: 0.05))
        #expect(window.samples == 12_000..<48_000)
        #expect(window.seconds == 0.25...1)
        #expect(SoundArcCritic.Window(from: 0, to: 0.05, duration: 1, minimum: 0.05) == nil)
    }
}
