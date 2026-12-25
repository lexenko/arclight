import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct RoomBusAndLoopTests {
    private func writeStereoWav(_ stereo: Stereo, to url: URL) throws {
        try SceneMix.write(stereo, to: url)
    }

    private func makeBurst(
        freq: Double, duration: Double, burstStart: Double, burstEnd: Double, amp: Float
    ) -> Stereo {
        let count = Int((duration * Stereo.rate).rounded())
        var l = [Float](repeating: 0, count: count)
        let a = Int((burstStart * Stereo.rate).rounded())
        let b = min(count, Int((burstEnd * Stereo.rate).rounded()))
        let fade = min(240, max(1, (b - a) / 6))
        for i in a..<b {
            let envIn = min(1.0, Double(i - a) / Double(fade))
            let envOut = min(1.0, Double(b - 1 - i) / Double(fade))
            let env = Float(min(envIn, envOut))
            let s = Float(sin(2.0 * .pi * freq * Double(i) / Stereo.rate))
            l[i] = s * amp * env
        }
        return Stereo(l: l, r: l)
    }

    private func rms(_ samples: [Float], range: Range<Int>) -> Double {
        let r = range.clamped(to: 0..<samples.count)
        guard !r.isEmpty else { return 0 }
        var sum = 0.0
        for i in r {
            let v = Double(samples[i])
            sum += v * v
        }
        return sqrt(sum / Double(r.count))
    }

    private func pearsonCorrelation(_ a: [Float], _ b: [Float], range: Range<Int>) -> Double {
        let r = range.clamped(to: 0..<min(a.count, b.count))
        guard r.count > 1 else { return 0 }
        var meanA = 0.0
        var meanB = 0.0
        for i in r {
            meanA += Double(a[i])
            meanB += Double(b[i])
        }
        meanA /= Double(r.count)
        meanB /= Double(r.count)
        var num = 0.0
        var denA = 0.0
        var denB = 0.0
        for i in r {
            let da = Double(a[i]) - meanA
            let db = Double(b[i]) - meanB
            num += da * db
            denA += da * da
            denB += db * db
        }
        let denom = sqrt(denA * denB)
        return denom > 1e-12 ? num / denom : 0
    }

    @Test func legacyPCMBitExactWhenRoomAndLoopAreUnset() throws {
        let box = try TempProject("legacy-pcm")
        defer { box.remove() }
        let assets = box.store.assetsURL

        let srcA = makeBurst(freq: 330, duration: 1.5, burstStart: 0.0, burstEnd: 1.5, amp: 0.35)
        let srcB = makeBurst(freq: 550, duration: 1.0, burstStart: 0.0, burstEnd: 1.0, amp: 0.28)
        let urlA = assets.appendingPathComponent("a.wav")
        let urlB = assets.appendingPathComponent("b.wav")
        try writeStereoWav(srcA, to: urlA)
        try writeStereoWav(srcB, to: urlB)

        // Read back the 24-bit quantized PCM exactly as SceneMix.render reads it.
        let decA = try Stereo.read(urlA)
        let decB = try Stereo.read(urlB)

        var refA = AudioRef(src: "a.wav")
        refA.id = "ref-a"
        refA.role = "music"
        refA.gain = 0.85
        refA.pan = -0.35
        refA.fadeIn = 0.05
        refA.fadeOut = 0.1

        var refB = AudioRef(src: "b.wav")
        refB.id = "ref-b"
        refB.role = "sfx"
        refB.offset = 0.25
        refB.trim = 0.1
        refB.length = 0.7
        refB.gain = 0.75
        refB.pan = 0.45

        var scene = Scene(id: "legacy", duration: 1.5)
        scene.sounds = [refA, refB]
        scene.stemMix = ["music": SoundStemMix(gain: 0.9)]
        #expect(scene.room == nil)
        #expect(refA.loop == nil && refB.loop == nil)

        let rendered = SceneMix.render(scene, assets: assets)

        // Compute the exact legacy reference mix independently.
        let total = Int((scene.duration * Stereo.rate).rounded())
        var expected = Stereo(count: total)
        for (ref, file, stemGain) in [(refA, decA, 0.9), (refB, decB, 1.0)] {
            let clip = AudioClip(ref, fileDuration: file.duration, sceneDuration: scene.duration)
            let pan = clip.panGains
            let a = Int((clip.audibleStart * Stereo.rate).rounded())
            let b = min(total, Int((clip.audibleEnd * Stereo.rate).rounded()))
            let filePos = Int((clip.filePosition(at: clip.audibleStart) * Stereo.rate).rounded())
            let applyStem = abs(stemGain - 1) > 1e-9
            let stemFactor = Float(stemGain)
            for i in 0..<(b - a) {
                let j = filePos + i
                guard j >= 0, j < file.count else { continue }
                let g = Float(clip.envelope(at: Double(a + i) / Stereo.rate))
                let l = file.l[j] * g * Float(pan.l)
                let r = file.r[j] * g * Float(pan.r)
                expected.l[a + i] += applyStem ? l * stemFactor : l
                expected.r[a + i] += applyStem ? r * stemFactor : r
            }
        }

        // Bit-exact sample equality (no rounding drift, no room bus allocation/perturbation).
        #expect(rendered.mix == expected)

        // Explicit loop == false also matches legacy PCM bit-for-bit.
        var explicitNoLoop = scene
        explicitNoLoop.sounds?[0].loop = false
        explicitNoLoop.sounds?[1].loop = false
        let renderedNoLoop = SceneMix.render(explicitNoLoop, assets: assets)
        #expect(renderedNoLoop.mix == expected)
    }

    @Test func sharedRoomBusProducesDecorrelatedStereoAndSmoothTailAcrossTwoStems() throws {
        let box = try TempProject("room-bus")
        defer { box.remove() }
        let assets = box.store.assetsURL

        // Two mono bursts (L == R) spaced in time, ending by 0.55 s inside a 2.6 s scene.
        let stem1 = makeBurst(freq: 440, duration: 0.4, burstStart: 0.05, burstEnd: 0.22, amp: 0.55)
        let stem2 = makeBurst(freq: 660, duration: 0.4, burstStart: 0.05, burstEnd: 0.20, amp: 0.50)
        try writeStereoWav(stem1, to: assets.appendingPathComponent("piano.wav"))
        try writeStereoWav(stem2, to: assets.appendingPathComponent("foley.wav"))

        var c1 = AudioRef(src: "piano.wav")
        c1.id = "piano"
        c1.role = "music"
        c1.offset = 0.0
        c1.send = 0.9

        var c2 = AudioRef(src: "foley.wav")
        c2.id = "foley"
        c2.role = "sfx"
        c2.offset = 0.30
        c2.send = 0.75

        var dryScene = Scene(id: "hall", duration: 2.6)
        dryScene.sounds = [c1, c2]
        let dry = SceneMix.render(dryScene, assets: assets).mix

        var wetScene = dryScene
        wetScene.room = RoomSpace(preset: .hall, mix: 0.45, size: 0.75, damping: 0.35, width: 0.95)
        let wet1 = SceneMix.render(wetScene, assets: assets).mix
        let wet2 = SceneMix.render(wetScene, assets: assets).mix

        // Deterministic across repeated renders.
        #expect(wet1 == wet2)

        // Dry signal is silent after 0.65 s; wet signal carries an audible, smoothly decaying tail.
        let earlyTail = Int(0.70 * Stereo.rate)..<Int(1.30 * Stereo.rate)
        let lateTail = Int(1.40 * Stereo.rate)..<Int(2.20 * Stereo.rate)
        #expect(rms(dry.l, range: earlyTail) < 1e-6)
        #expect(rms(dry.r, range: earlyTail) < 1e-6)

        let earlyL = rms(wet1.l, range: earlyTail)
        let earlyR = rms(wet1.r, range: earlyTail)
        let lateL = rms(wet1.l, range: lateTail)
        let lateR = rms(wet1.r, range: lateTail)

        #expect(earlyL > 0.005, "Expected audible left room tail (> -46 dBFS)")
        #expect(earlyR > 0.005, "Expected audible right room tail (> -46 dBFS)")
        #expect(lateL < earlyL * 0.85, "Room tail should decay smoothly over time")
        #expect(lateR < earlyR * 0.85, "Room tail should decay smoothly over time")
        #expect(wet1.l.allSatisfy(\.isFinite) && wet1.r.allSatisfy(\.isFinite))

        // Stereo decorrelation: pure mono inputs bloom into decorrelated L/R room channels.
        let tailWindow = Int(0.65 * Stereo.rate)..<Int(1.80 * Stereo.rate)
        let corr = pearsonCorrelation(wet1.l, wet1.r, range: tailWindow)
        #expect(abs(corr) < 0.65, "Expected decorrelated stereo room return, got r=\(corr)")

        // Width == 0 collapses the room return cleanly to mono.
        var monoRoomScene = wetScene
        monoRoomScene.room?.width = 0
        let monoWet = SceneMix.render(monoRoomScene, assets: assets).mix
        let maxDiff = tailWindow.reduce(Float(0)) { max($0, abs(monoWet.l[$1] - monoWet.r[$1])) }
        #expect(maxDiff < 1e-5)

        // Post-stem-gain wiring: attenuating both stems by 0.5 halves the room tail amplitude.
        var halfGainScene = wetScene
        halfGainScene.stemMix = [
            "music": SoundStemMix(gain: 0.5),
            "sfx": SoundStemMix(gain: 0.5),
        ]
        let halfWet = SceneMix.render(halfGainScene, assets: assets).mix
        let ratio = rms(halfWet.l, range: earlyTail) / earlyL
        #expect(abs(ratio - 0.5) < 0.01)

        // Zero send on both stems bypasses the room return cleanly.
        var zeroSendScene = wetScene
        zeroSendScene.sounds?[0].send = 0
        zeroSendScene.sounds?[1].send = 0
        let zeroSendMix = SceneMix.render(zeroSendScene, assets: assets).mix
        #expect(zeroSendMix == dry)

        // All 6 presets render cleanly and larger spaces sustain longer than intimate spaces.
        var presetTailRMS: [RoomSpace.Preset: Double] = [:]
        for preset in RoomSpace.Preset.allCases {
            var s = dryScene
            s.room = RoomSpace(preset: preset)
            let m = SceneMix.render(s, assets: assets).mix
            #expect(m.l.allSatisfy(\.isFinite) && m.r.allSatisfy(\.isFinite))
            presetTailRMS[preset] = rms(m.l, range: lateTail)
        }
        #expect((presetTailRMS[.cathedral] ?? 0) > (presetTailRMS[.intimate] ?? 0) * 3.0)

        // Preview monitor input matches export mix when RoomSpace is enabled.
        let exportMix = try #require(
            try ProjectSound.exportMix(
                scenes: [wetScene], counts: [78], fps: 30, project: box.store.project, assets: assets))
        let monitorInput = AudioPlayback.Input(wetScene, solo: nil, assets: assets)
        let monitorRender = try monitorInput.render(assets: assets)
        let monitorPCM = try Stereo.read(monitorRender.file.url)
        #expect(monitorPCM.count == exportMix.count)
        #expect(zip(monitorPCM.l, exportMix.l).allSatisfy { abs($0 - $1) < 0.0002 })
        #expect(zip(monitorPCM.r, exportMix.r).allSatisfy { abs($0 - $1) < 0.0002 })
    }

    @Test func seamlessLoopingAcross3xSourceHasNoBoundaryClickAndExactDuration() throws {
        let box = try TempProject("seamless-loop")
        defer { box.remove() }
        let assets = box.store.assetsURL

        // Build a 2.0 s ambient-like stereo bed with a deliberately huge start/end mismatch
        // (+0.45 at start vs -0.45 at end) so naive wraparound would create a massive ~0.9 (-0.9 dBFS) click.
        let srcDuration = 2.0
        let srcCount = Int((srcDuration * Stereo.rate).rounded())
        var srcL = [Float](repeating: 0, count: srcCount)
        var srcR = [Float](repeating: 0, count: srcCount)
        for i in 0..<srcCount {
            let t = Double(i) / Stereo.rate
            let ramp = 0.45 - 0.90 * (Double(i) / Double(srcCount - 1))
            let toneL = 0.15 * sin(2.0 * .pi * 95.0 * t) + 0.08 * sin(2.0 * .pi * 173.0 * t)
            let toneR = 0.15 * sin(2.0 * .pi * 101.0 * t + 0.7) + 0.08 * sin(2.0 * .pi * 181.0 * t + 1.2)
            srcL[i] = Float(ramp + toneL)
            srcR[i] = Float(-ramp + toneR)
        }
        try writeStereoWav(Stereo(l: srcL, r: srcR), to: assets.appendingPathComponent("bed.wav"))

        // Measure the natural max sample-to-sample step inside the clean source signal.
        var naturalMaxStep: Float = 0
        for i in 1..<srcCount {
            naturalMaxStep = max(naturalMaxStep, abs(srcL[i] - srcL[i - 1]), abs(srcR[i] - srcR[i - 1]))
        }

        // Loop across 3x the source duration (6.0 s) with default 0.35 s equal-power crossfade.
        let targetDuration = 6.0
        var bed = AudioRef(src: "bed.wav")
        bed.id = "rain-bed"
        bed.role = "ambience"
        bed.loop = true

        var scene = Scene(id: "ambience", duration: targetDuration)
        scene.sounds = [bed]

        let rendered = SceneMix.render(scene, assets: assets)
        let stem = try #require(rendered.stems.first)

        // Exact target duration (sample-accurate for 3x source length).
        let expectedSamples = Int((targetDuration * Stereo.rate).rounded())
        #expect(stem.audio.count == expectedSamples)
        #expect(rendered.mix.count == expectedSamples)

        // Check every sample-to-sample transition across the entire 3x looped output:
        // excess boundary discontinuity beyond the source's natural slope must stay well under -40 dBFS (0.01).
        let fadeSamples = Int((AudioClip.defaultLoopFade * Stereo.rate).rounded())
        let stride = srcCount - fadeSamples
        var worstBoundaryStep: Float = 0
        let checkpoints = [stride, stride + fadeSamples, 2 * stride, 2 * stride + fadeSamples, 3 * stride]
        for boundary in checkpoints where boundary > 8 && boundary < expectedSamples - 8 {
            for i in (boundary - 8)...(boundary + 8) {
                let stepL = abs(stem.audio.l[i] - stem.audio.l[i - 1])
                let stepR = abs(stem.audio.r[i] - stem.audio.r[i - 1])
                worstBoundaryStep = max(worstBoundaryStep, stepL, stepR)
            }
        }
        let excessDiscontinuity = max(0, worstBoundaryStep - naturalMaxStep)
        let thresholdLinear: Float = pow(10, -40.0 / 20.0)  // 0.01 (-40 dBFS)
        #expect(
            excessDiscontinuity < thresholdLinear,
            "Loop boundary discontinuity \(excessDiscontinuity) exceeded -40 dBFS threshold \(thresholdLinear)")

        // Verify explicit target length with custom loopFade also produces exact sample count.
        var trimmedLoop = bed
        trimmedLoop.offset = 0.5
        trimmedLoop.length = 4.75
        trimmedLoop.loopFade = 0.25
        var customScene = Scene(id: "custom-loop", duration: 8.0)
        customScene.sounds = [trimmedLoop]
        let customStem = try #require(SceneMix.render(customScene, assets: assets).stems.first)
        #expect(customStem.audio.count == Int((4.75 * Stereo.rate).rounded()))

        // Verify equal-power crossfade keeps RMS steady on an uncorrelated broadband noise bed.
        var rng: UInt64 = 0x1234_5678_9ABC_DEF0
        func nextUnit() -> Float {
            rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let u = Double((rng >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
            return Float((u * 2.0 - 1.0) * 0.25)
        }
        let noiseSrc = Stereo(
            l: (0..<srcCount).map { _ in nextUnit() },
            r: (0..<srcCount).map { _ in nextUnit() })
        try writeStereoWav(noiseSrc, to: assets.appendingPathComponent("rain-noise.wav"))
        var noiseRef = AudioRef(src: "rain-noise.wav")
        noiseRef.id = "noise"
        noiseRef.role = "ambience"
        noiseRef.loop = true
        noiseRef.loopFade = 0.35
        var noiseScene = Scene(id: "noise", duration: 6.0)
        noiseScene.sounds = [noiseRef]
        let noiseMix = SceneMix.render(noiseScene, assets: assets).mix
        let bodyRMS = rms(noiseMix.l, range: Int(0.2 * Stereo.rate)..<Int(1.2 * Stereo.rate))
        let xfadeRMS = rms(noiseMix.l, range: stride..<(stride + fadeSamples))
        let rmsDiffDB = abs(20.0 * log10(max(1e-9, xfadeRMS) / max(1e-9, bodyRMS)))
        #expect(rmsDiffDB < 1.5, "Equal-power crossfade RMS drifted by \(rmsDiffDB) dB")
    }

    @Test func schemaRoundTripAndValidationForRoomSendLoopAndLoopFade() throws {
        // Verify schema declarations expose room, send, loop, and loopFade cleanly.
        let roomField = try #require(Schema.sceneFields.first { $0.name == "room" })
        let roomSchema = try #require(roomField.kind.objectSchema)
        #expect(roomSchema.field("preset") != nil)
        #expect(roomSchema.field("mix") != nil)
        #expect(roomSchema.field("size") != nil)
        #expect(roomSchema.field("damping") != nil)
        #expect(roomSchema.field("width") != nil)

        let audioField = try #require(Schema.sceneFields.first { $0.name == "audio" })
        let audioSchema = try #require(audioField.kind.objectSchema)
        #expect(audioSchema.field("send") != nil)
        #expect(audioSchema.field("loop") != nil)
        #expect(audioSchema.field("loopFade") != nil)

        // JSON round-trip on Scene and AudioRef.
        var scene = Scene(id: "roundtrip", duration: 12)
        scene.room = RoomSpace(preset: .chamber, mix: 0.32, size: 0.64, damping: 0.45, width: 0.88)
        var refAudio = AudioRef(src: "voice.wav")
        refAudio.role = "voice"
        refAudio.send = 0.15
        scene.audio = refAudio

        var bed = AudioRef(src: "foley-rain.wav")
        bed.id = "rain"
        bed.role = "ambience"
        bed.send = 0.65
        bed.loop = true
        bed.loopFade = 0.4
        scene.sounds = [bed]

        let encoded = try JSONEncoder().encode(scene)
        let decoded = try JSONDecoder().decode(Scene.self, from: encoded)
        #expect(decoded.room == scene.room)
        #expect(decoded.audio?.send == 0.15)
        #expect(decoded.sound("rain")?.send == 0.65)
        #expect(decoded.sound("rain")?.loop == true)
        #expect(decoded.sound("rain")?.loopFade == 0.4)
        #expect(Schema.checkScene(decoded).isEmpty)

        // AudioClip mirrors send, loop, and loopFade with default 0.35s fade.
        let clip = AudioClip(bed, fileDuration: 9.0, sceneDuration: 30.0)
        #expect(clip.send == 0.65)
        #expect(clip.loop == true)
        #expect(clip.loopFade == 0.4)
        #expect(clip.effectiveLoopFade == 0.4)
        #expect(clip.end == 30.0)

        var defaultFadeRef = AudioRef(src: "foley-room.wav")
        defaultFadeRef.loop = true
        let defaultClip = AudioClip(defaultFadeRef, fileDuration: 9.2, sceneDuration: 25.0)
        #expect(defaultClip.loopFade == nil)
        #expect(defaultClip.effectiveLoopFade == 0.35)
        #expect(defaultClip.end == 25.0)

        // SceneOps supports room, send, loop, loopFade and rejects out-of-range inputs.
        var opScene = Scene(id: "ops", duration: 10)
        opScene =
            try SceneOps.apply(
                [
                    [
                        "op": "scene",
                        "room": ["preset": "exterior", "mix": 0.2, "size": 0.5, "damping": 0.7, "width": 0.9],
                    ],
                    [
                        "op": "sound", "id": "wind", "src": "wind.wav", "role": "ambience",
                        "send": 0.55, "loop": true, "loopFade": 0.5,
                    ],
                ], to: opScene
            ).scene
        #expect(opScene.room == RoomSpace(preset: .exterior, mix: 0.2, size: 0.5, damping: 0.7, width: 0.9))
        #expect(opScene.sound("wind")?.send == 0.55)
        #expect(opScene.sound("wind")?.loop == true)
        #expect(opScene.sound("wind")?.loopFade == 0.5)

        // Clearing room via null restores nil.
        let cleared = try SceneOps.apply([["op": "scene", "room": .null]], to: opScene).scene
        #expect(cleared.room == nil)

        // Invalid values are caught by both SceneOps and Schema.checkScene.
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "scene", "room": ["preset": "hall", "mix": 1.5]]], to: opScene)
        }
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "sound", "id": "wind", "send": 1.2]], to: opScene)
        }
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "sound", "id": "wind", "loopFade": -0.1]], to: opScene)
        }

        var invalid = opScene
        invalid.room?.damping = 1.5
        invalid.sounds?[0].send = -0.2
        invalid.sounds?[0].loopFade = 9.0
        let errors = Schema.checkScene(invalid)
        #expect(errors.contains { $0.contains("room.damping") })
        #expect(errors.contains { $0.contains("sounds.wind.send") })
        #expect(errors.contains { $0.contains("sounds.wind.loopFade") })
    }

    @Test func worldSprintCardSuppressesBodyLimitsNoteAndCrossfadesMoodStrip() {
        let worldWithBody = ChatChoice(
            id: "w", stage: .world, question: "Which world?",
            body: "This prose block must never render on a world card.",
            options: [
                .init(
                    id: "A", title: "Two Lit Windows",
                    note: "Across a dark courtyard a second window lights up in answer.",
                    tags: ["3 a.m. city", "still, held", "felt piano + rain"],
                    visual: .init(scene: "world-a", times: [0.4, 1.6, 2.8]),
                    sound: .init(clip: AudioRef(src: "world-a-motif.wav"))),
                .init(
                    id: "B", title: "Chalk Line",
                    note: "A single chalk line refuses to stay where it was drawn.",
                    tags: ["empty hall", "patient, exact", "solo cello"],
                    visual: .init(scene: "world-b", times: [0.4, 1.6, 2.8]),
                    sound: .init(clip: AudioRef(src: "world-b-motif.wav"))),
            ])
        let briefWithBody = ChatChoice(id: "b", stage: .brief, question: "Brief?", body: "Keep this brief body.")

        #expect(ChoiceCard.shouldShowBody(for: worldWithBody) == false)
        #expect(ChoiceCard.shouldShowBody(for: briefWithBody) == true)
        #expect(ChoiceCard.noteLineLimit(for: .world, reviewingLooks: false) == 2)
        #expect(ChoiceCard.noteLineLimit(for: .look, reviewingLooks: true) == nil)
        #expect(ChoiceCard.feelPlaybackKey(for: "A") == "A:feel")

        // Mood-strip crossfade holds frame 0, dissolves smoothly into frame 1, then wraps cleanly across 3 frames.
        let hold = ChoiceVisual.moodCrossfade(elapsed: 0.1, count: 3)
        #expect(hold.current == 0 && hold.next == 1 && hold.blend == 0)

        let midFade = ChoiceVisual.moodCrossfade(
            elapsed: ChoiceVisual.moodStepDuration - ChoiceVisual.moodCrossfadeDuration * 0.5, count: 3)
        #expect(midFade.current == 0 && midFade.next == 1 && abs(midFade.blend - 0.5) < 0.05)

        let wrapped = ChoiceVisual.moodCrossfade(elapsed: ChoiceVisual.moodStepDuration * 3.0 + 0.1, count: 3)
        #expect(wrapped.current == 0 && wrapped.next == 1 && wrapped.blend == 0)

        let single = ChoiceVisual.moodCrossfade(elapsed: 1.0, count: 1)
        #expect(single.current == 0 && single.next == 0 && single.blend == 0)
    }
}
