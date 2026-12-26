import AppKit
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct SoundStudioTests {
    @MainActor @Test func rangeKeysRespectStudioWithSelectedLayer() throws {
        let (doc, project) = try makeDoc(scene: EditorDocumentTests.scene)
        defer { project.remove() }
        func press(
            _ key: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = [], handled: Bool = true
        ) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0,
                    context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            let result = KeyCommands.routeEditorKey(event, doc: doc) { _ in Issue.record("Unexpected cinema toggle") }
            #expect(handled ? result == nil : result === event)
        }

        doc.selection = "title"
        doc.timelineUI.focused = false
        doc.time = 0.5
        try press("i", 34)
        doc.time = 3.5
        try press("o", 31)
        #expect(doc.scene.node("title")?.start == 0.5)
        #expect(doc.scene.node("title")?.end == 3.5)
        let picture = doc.scene
        let edits = doc.undoStack.count
        doc.workArea = 0...2
        doc.setSoundStudioActive(true)
        doc.time = 1
        try press("i", 34)
        #expect(doc.soundStudio.range?.startFrame == Int(doc.fps.rounded()))
        doc.time = 3
        try press("o", 31)
        #expect(doc.soundStudio.range?.endFrameExclusive == Int((3 * doc.fps).rounded()))
        let marked = try #require(doc.soundStudio.range)
        doc.time = 2
        try press("i", 34, [.option, .command], handled: false)
        try press("o", 31, .command, handled: false)
        try press("i", 34, .option, handled: false)
        try press("o", 31, .shift, handled: false)
        try press("x", 7, [.option, .shift], handled: false)
        #expect(doc.soundStudio.range == marked)
        #expect(doc.scene == picture)
        try press("x", 7, .option)
        #expect(doc.soundStudio.range == nil)
        #expect(doc.workArea == 0...2)
        #expect(doc.selection == "title")
        #expect(doc.scene == picture)
        #expect(doc.undoStack.count == edits)

        doc.setSoundStudioActive(false)
        try press("x", 7, .option)
        #expect(doc.scene.node("title")?.start == nil)
        #expect(doc.scene.node("title")?.end == nil)
    }

    @MainActor @Test func contextDraftOutsideRangeKeepsSelectionAndClickedMoment() throws {
        let box = try TempProject(scenes: [Scene(id: "range", duration: 10)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        doc.setSoundRange(frames: 30, endExclusive: 60)
        let selection = try #require(doc.soundStudio.range)
        let target = doc.makeSoundTimelineTarget(at: 8, stem: .music)
        #expect(target.momentSeconds == 8)
        #expect(target.range == selection)
        doc.draftSoundTimelineAction(.matchPicture, target: target)
        let entry = try #require(doc.chat.annotations.first)
        #expect(entry.soundRequest == SoundRequestSummary(action: .matchPicture, range: selection))
        doc.chat.draft = "Keep the last pause."
        let request = try #require(SoundTimelinePrompt.messageWithoutContext(doc.chat.composedText))
        #expect(request == entry.note + "\n\nKeep the last pause.")
        #expect(SoundTimelinePrompt.messageWithoutContext("My edit — keep the pause.") == nil)
        #expect(SoundTimelinePrompt.messageWithoutContext(entry.reference) == nil)
        #expect(doc.chat.composedText.contains("range startFrame=30"))
        #expect(doc.chat.composedText.contains("endFrameExclusive=60"))
        #expect(doc.soundStudio.range == selection)
    }

    @MainActor @Test func pendingComparisonNeverPreparesRegularMixForScrubbing() throws {
        var scene = Scene(id: "comparison", duration: 1)
        scene.sounds = [AudioRef(src: "tone.wav")]
        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        try writeToneWav(
            to: box.store.assetsURL.appendingPathComponent("tone.wav"), freq: 440, duration: 1, amplitude: 0.1)
        let doc = try EditorDocument(url: box.url)
        doc.scrubAudio = true
        doc.soundStudio.comparison.active = true
        doc.soundStudio.comparison.preparing = true
        AudioPlayback.attach(doc)
        #expect(!doc.preparingAudio)
        AudioPlayback.audition(doc)
        #expect(!doc.preparingAudio)
        doc.soundStudio.comparison.reset()
        AudioPlayback.audition(doc)
        #expect(doc.preparingAudio)
    }

    @MainActor @Test func comparisonFollowsSelectionAndLoopAfterCapture() async throws {
        let box = try TempProject(scenes: [Scene(id: "range", duration: 10)])
        defer { box.remove() }
        let doc = try EditorDocument(url: box.url)
        doc.setSoundRange(from: 2, to: 4)
        doc.captureSoundBaseline()
        defer { doc.endSoundComparison() }
        #expect(doc.soundStudio.comparison.window == 2...4)
        func flush() async {
            await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
        }
        doc.setSoundRange(from: 6, to: 8)
        await flush()
        #expect(doc.soundStudio.comparison.window == 6...8)
        doc.loopSoundRange()
        doc.clearSoundRange()
        await flush()
        #expect(doc.soundStudio.comparison.window == 6...8)
        doc.workArea = 1...3
        await flush()
        #expect(doc.soundStudio.comparison.window == 1...3)
        doc.loopEnabled = false
        await flush()
        #expect(doc.soundStudio.comparison.window == 0...10)
    }

    @Test func voiceSendUsesDisplayedRoleUnlessOverridden() {
        var ref = AudioRef(src: "vo.wav")
        #expect(RoomBus.effectiveSend(for: ref, isReference: true) == 0.25)
        #expect(RoomBus.effectiveSend(for: ref, isReference: false) == 1)
        ref.role = "music"
        #expect(RoomBus.effectiveSend(for: ref, isReference: true) == 1)
        ref.role = "voice"
        #expect(RoomBus.effectiveSend(for: ref, isReference: false) == 0.25)
        ref.send = 0.7
        #expect(RoomBus.effectiveSend(for: ref, isReference: true) == 0.7)
    }

    @Test func longWindowIncludesEarlierRoomTailAndSkipsLocalNormalization() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        try writeToneWav(to: assets.appendingPathComponent("bell.wav"), freq: 330, duration: 1, amplitude: 0.25)
        var scene = Scene(id: "tail", duration: 4)
        scene.sounds = [AudioRef(src: "bell.wav")]
        scene.room = RoomSpace(preset: .cathedral)
        let full = SceneMix.render(scene, assets: assets, retainStems: false).mix
        let expected = Array(full.l[72000..<120000])
        scene.duration = 3600
        scene.sounds?[0].offset = 3300
        func window() -> [Float] {
            SoundCompareMix.renderWindow(scene, assets: assets, range: 3301.5...3302.5).audio.l
        }
        let actual = window()
        #expect(actual.count == expected.count)
        #expect(expected.prefix(12000).contains { abs($0) > 0.0001 })
        #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 0.00001 })
        scene.loudness = -14
        #expect(window() == actual)
    }

    @Test func worldPreviewUsesPlacedMotifOnceAndSoundCandidatesStillLayer() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        try writeToneWav(to: assets.appendingPathComponent("theme.wav"), freq: 330, duration: 1, amplitude: 0.1)
        var scene = Scene(id: "pitch", duration: 1)
        scene.sounds = [AudioRef(src: "theme.wav")]
        let clip = AudioRef(src: "assets/theme.wav")
        func peak(_ world: Bool) throws -> Float {
            let file = try SceneMix.preview(clip, in: scene, assets: assets, reusePlacedClip: world)
            defer { try? FileManager.default.removeItem(at: file) }
            return try Stereo.read(file).peak
        }
        #expect(abs(try peak(true) - 0.1) < 0.001)
        #expect(abs(try peak(false) - 0.2) < 0.001)
        scene.duration = 6
        scene.sounds?[0].offset = 4
        scene.loudness = -19
        let file = try SceneMix.preview(clip, in: scene, assets: assets, reusePlacedClip: true)
        defer { try? FileManager.default.removeItem(at: file) }
        let preview = try Stereo.read(file)
        let reviewed = SceneMix.master(SceneMix.render(scene, assets: assets).mix, loudness: scene.loudness)
        #expect(preview.count == reviewed.count)
        #expect(preview.peak > 0)
        #expect(zip(preview.l, reviewed.l).allSatisfy { abs($0 - $1) < 0.00005 })
        scene.loudness = nil
        scene.sounds = nil
        #expect(abs(try peak(true) - 0.1) < 0.001)
    }

    @Test func comparisonClockOnlyPlaysInsideSelection() {
        let range = 3.0...5.0
        #expect(SoundStudioComparison.localTime(2, window: range) == nil)
        #expect(SoundStudioComparison.localTime(3, window: range) == 0)
        #expect(SoundStudioComparison.localTime(4.5, window: range) == 1.5)
        #expect(SoundStudioComparison.localTime(5, window: range) == nil)
    }

    @Test func longComparisonHonorsLoopsRoomAndStemMute() throws {
        let project = try TempProject()
        defer { project.remove() }
        let assets = project.store.assetsURL
        try writeToneWav(to: assets.appendingPathComponent("bed.wav"), freq: 330, duration: 0.4, amplitude: 0.1)
        var scene = Scene(id: "hours", duration: 3600)
        var bed = AudioRef(src: "bed.wav")
        bed.role = "ambience"
        bed.loop = true
        scene.sounds = [bed]
        func render() -> Stereo {
            SoundCompareMix.renderWindow(scene, assets: assets, range: 3330...3331).audio
        }
        let dry = render()
        #expect(dry.count == 48000)
        #expect(dry.peak > 0.01)
        scene.room = RoomSpace(preset: .hall)
        #expect(render().l != dry.l)
        scene.stemMix = ["ambience": SoundStemMix(mute: true)]
        #expect(render().peak == 0)
    }

    private func writeToneWav(to url: URL, freq: Double, duration: Double, amplitude: Float) throws {
        let count = Int((duration * Stereo.rate).rounded())
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let s = sin(2.0 * .pi * freq * Double(i) / Stereo.rate)
            l[i] = Float(s) * amplitude
            r[i] = Float(s) * amplitude
        }
        try SceneMix.write(Stereo(l: l, r: r), to: url)
    }

    @Test func stemMixJSONRoundTripAndPCMParity() throws {
        let box = try TempProject()
        defer { box.remove() }
        let assets = box.store.assetsURL
        let musicURL = assets.appendingPathComponent("score.wav")
        let sfxURL = assets.appendingPathComponent("tap.wav")
        try writeToneWav(to: musicURL, freq: 220, duration: 1.5, amplitude: 0.3)
        try writeToneWav(to: sfxURL, freq: 880, duration: 1.5, amplitude: 0.25)

        var musicRef = AudioRef(src: "score.wav")
        musicRef.id = "bed"
        musicRef.role = "music"
        musicRef.gain = 0.8
        var sfxRef = AudioRef(src: "tap.wav")
        sfxRef.id = "tap"
        sfxRef.role = "sfx"

        var legacyScene = Scene(id: "s1", duration: 1.5)
        legacyScene.sounds = [musicRef, sfxRef]

        // JSON round-trip preserves nil stemMix and unknown keys when present.
        let encodedLegacy = try JSONEncoder().encode(legacyScene)
        let decodedLegacy = try JSONDecoder().decode(Scene.self, from: encodedLegacy)
        #expect(decodedLegacy.stemMix == nil)

        // Exact PCM parity when stemMix is nil vs empty / neutral.
        let baselinePCM = SceneMix.render(legacyScene, assets: assets).mix
        var neutralScene = legacyScene
        neutralScene.stemMix = ["music": SoundStemMix(gain: 1, mute: nil)]
        let neutralPCM = SceneMix.render(neutralScene, assets: assets).mix
        #expect(baselinePCM == neutralPCM)

        // Non-neutral stem gain & mute apply cleanly across SceneMix, ProjectSound, and AudioPlayback.Input.
        var mixedScene = legacyScene
        mixedScene.stemMix = [
            "music": SoundStemMix(gain: 0.5, mute: nil),
            "sfx": SoundStemMix(gain: nil, mute: true),
            "custom_role": SoundStemMix(gain: 1.25, mute: nil),
        ]
        let roundTripped = try JSONDecoder().decode(Scene.self, from: try JSONEncoder().encode(mixedScene))
        #expect(roundTripped.stemMix?["music"]?.gain == 0.5)
        #expect(roundTripped.stemMix?["sfx"]?.isMuted == true)
        #expect(roundTripped.stemMix?["custom_role"]?.gain == 1.25)

        // Stem mute hides sfx from audibleClips while preserving clip-level mute == nil.
        #expect(roundTripped.audibleClips.map(\.id) == ["bed"])
        #expect(roundTripped.sound("tap")?.mute == nil)

        // Monitor input matches export PCM sample-for-sample.
        let exportPCM = try #require(
            try ProjectSound.exportMix(
                scenes: [roundTripped], counts: [45], fps: 30, project: box.store.project, assets: assets))
        let monitorInput = AudioPlayback.Input(roundTripped, solo: nil, assets: assets)
        let monitorMix = try monitorInput.render(assets: assets)
        let monitorWav = try Stereo.read(monitorMix.file.url)
        #expect(monitorWav.count == exportPCM.count)
        #expect(zip(monitorWav.l, exportPCM.l).allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(zip(monitorWav.r, exportPCM.r).allSatisfy { abs($0 - $1) < 0.0001 })

        // Verify 0.5 gain reduced music amplitude by half (~6 dB) relative to music-only baseline.
        var musicOnly = Scene(id: "m", duration: 1.5)
        musicOnly.sounds = [musicRef]
        let musicFull = SceneMix.render(musicOnly, assets: assets).mix
        let mixedRendered = SceneMix.render(roundTripped, assets: assets).mix
        #expect(abs(mixedRendered.peak - musicFull.peak * 0.5) < 0.0001)
    }

    @Test func stemMixSceneOpAndValidation() throws {
        var scene = Scene(id: "ops", duration: 5)
        let r1 = try SceneOps.apply(
            [["op": "stem_mix", "role": "music", "gain": 0.5, "mute": false]], to: scene)
        scene = r1.scene
        #expect(scene.stemMix?["music"]?.gain == 0.5)
        #expect(scene.stemMix?["music"]?.mute == nil)
        #expect(Schema.checkScene(scene).isEmpty)

        // Patch mute only, keeping gain intact.
        let r2 = try SceneOps.apply([["op": "stem_mix", "role": "music", "mute": true]], to: scene)
        scene = r2.scene
        #expect(scene.stemMix?["music"]?.gain == 0.5)
        #expect(scene.stemMix?["music"]?.isMuted == true)

        // Reset both to neutral -> entry and stemMix dictionary omitted.
        let r3 = try SceneOps.apply([["op": "stem_mix", "role": "music", "gain": .null, "mute": .null]], to: scene)
        #expect(r3.scene.stemMix == nil)

        // Reject invalid role and out-of-range gain.
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "stem_mix", "role": "drums", "gain": 0.5]], to: scene)
        }
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "stem_mix", "role": "sfx", "gain": 4.5]], to: scene)
        }
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "stem_mix", "role": "sfx", "gain": -0.1]], to: scene)
        }

        // SchemaCheck catches manually corrupted out-of-range stemMix.
        var bad = Scene(id: "bad", duration: 5)
        bad.stemMix = ["voice": SoundStemMix(gain: 9.0, mute: nil)]
        #expect(Schema.checkScene(bad).contains { $0.contains("stemMix.voice.gain") })
    }

    @Test @MainActor func stableStemLayoutPreventsRowJumping() throws {
        var scene = Scene(id: "layout", duration: 10)
        var vo = AudioRef(src: "voice.wav")
        vo.offset = 0
        scene.audio = vo  // Untagged reference audio -> Voice

        var sfxA = AudioRef(src: "tap.wav")
        sfxA.id = "tap-a"
        sfxA.offset = 0.0
        sfxA.length = 1.0  // Untagged extra clip -> Foley

        var sfxB = AudioRef(src: "tap.wav")
        sfxB.id = "tap-b"
        sfxB.offset = 0.5  // Overlaps sfxA -> slot 1
        sfxB.length = 1.0

        var sfxC = AudioRef(src: "tap.wav")
        sfxC.id = "tap-c"
        sfxC.offset = 1.0  // Even abutting clips keep separate named lanes.
        sfxC.length = 1.0

        scene.sounds = [sfxA, sfxB, sfxC]

        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        try writeToneWav(
            to: box.store.assetsURL.appendingPathComponent("voice.wav"), freq: 300, duration: 2, amplitude: 0.3)
        try writeToneWav(
            to: box.store.assetsURL.appendingPathComponent("tap.wav"), freq: 600, duration: 2, amplitude: 0.3)

        let doc = try EditorDocument(url: box.url)
        let layout1 = doc.soundStemLayout(includeReference: true)

        // Fixed 4 stem rows in exact display order: Score, Ambience, Foley, Voice.
        #expect(layout1.rows.map(\.role) == [.music, .ambience, .sfx, .voice])
        #expect(layout1.rows.map(\.role.title) == ["Score", "Ambience", "Foley", "Voice"])
        #expect(layout1.row(for: .music)?.placements.isEmpty == true)
        #expect(layout1.row(for: .ambience)?.placements.isEmpty == true)
        #expect(layout1.row(for: .voice)?.placements.count == 1)
        #expect(layout1.row(for: .voice)?.placements.first?.isReference == true)
        #expect(layout1.row(for: .voice)?.placements.first?.isRoleInferred == true)

        let foley1 = try #require(layout1.row(for: .sfx))
        let slotA1 = foley1.placements.first { $0.ref.id == "tap-a" }?.slot
        let slotB1 = foley1.placements.first { $0.ref.id == "tap-b" }?.slot
        let slotC1 = foley1.placements.first { $0.ref.id == "tap-c" }?.slot
        #expect(slotA1 == 0)
        #expect(slotB1 == 1)
        #expect(slotC1 == 2)

        // Move tap-b past tap-c so it no longer overlaps tap-a; its named lane remains at 1 (no row jumping!).
        doc.editSoundClip(.sound(id: "tap-b"), grow: false) { $0.offset = 4.0 }
        let layout2 = doc.soundStemLayout(includeReference: true)
        let foley2 = try #require(layout2.row(for: .sfx))
        #expect(foley2.placements.first { $0.ref.id == "tap-b" }?.slot == 1)

        // Reassigning tap-b to Score moves only tap-b to Score slot 0.
        doc.assignSoundRole(.sound(id: "tap-b"), role: .music)
        let layout3 = doc.soundStemLayout(includeReference: true)
        #expect(layout3.row(for: .music)?.placements.map(\.ref.id) == ["tap-b"])
        #expect(layout3.row(for: .music)?.placements.first?.slot == 0)
        #expect(layout3.row(for: .sfx)?.placements.compactMap(\.ref.id).sorted() == ["tap-a", "tap-c"])
    }

    @Test func soundClipMacrosRoundTripAndCustomPreservation() {
        var ref = AudioRef(src: "synth.wav")
        ref.rate = 1.25
        ref.pitch = -3
        ref.reverse = true
        ref.pan = -0.4
        ref.duck = 9
        ref.automation = [[0, 1], [1, 0.5]]

        // Neutral starts at 0.
        #expect(SoundClipMacros.recognizeTone(ref) == .macro(0))
        #expect(SoundClipMacros.recognizeSpace(ref) == .preset(.dry))

        // Warm macro round-trip & unrelated DSP preservation.
        SoundClipMacros.applyTone(-0.6, to: &ref)
        if case .macro(let recognized) = SoundClipMacros.recognizeTone(ref) {
            #expect(abs(recognized - (-0.6)) < 0.03)
        } else {
            Issue.record("Expected recognized warm tone macro")
        }
        #expect(ref.lowpass != nil && ref.highpass == nil)
        #expect(ref.rate == 1.25 && ref.pitch == -3 && ref.reverse == true && ref.pan == -0.4 && ref.duck == 9)
        #expect(ref.automation?.count == 2)

        // Bright macro round-trip.
        SoundClipMacros.applyTone(0.75, to: &ref)
        if case .macro(let recognized) = SoundClipMacros.recognizeTone(ref) {
            #expect(abs(recognized - 0.75) < 0.03)
        } else {
            Issue.record("Expected recognized bright tone macro")
        }
        #expect(ref.highpass != nil && ref.lowpass == nil)

        // Zero clears tone fields.
        SoundClipMacros.applyTone(0, to: &ref)
        #expect(ref.lowpass == nil && ref.highpass == nil && ref.eq == nil)
        #expect(SoundClipMacros.recognizeTone(ref) == .macro(0))

        // Manual custom EQ/filter combination is recognized as Custom (never overwritten on read).
        ref.lowpass = 6000
        ref.eq = [0, 5, 0]
        #expect(SoundClipMacros.recognizeTone(ref) == .custom)

        // Space presets round-trip and preserve Tone & other DSP fields.
        for preset in SoundClipMacros.SpacePreset.allCases {
            SoundClipMacros.applySpace(preset, to: &ref)
            #expect(SoundClipMacros.recognizeSpace(ref) == .preset(preset))
            #expect(ref.lowpass == 6000 && ref.eq == [0, 5, 0])
        }

        // Plate or custom reverb is recognized as Custom.
        ref.reverb = 0.25
        ref.space = "plate"
        ref.width = 1.0
        #expect(SoundClipMacros.recognizeSpace(ref) == .custom)
    }

    @Test func soundCompareMixLoudnessMatchingAndCeiling() {
        // Construct two 1.0 s signals differing by ~12 dB.
        let count = Int(Stereo.rate)
        var loudL = [Float](repeating: 0, count: count)
        var quietL = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let s = Float(sin(2.0 * .pi * 440.0 * Double(i) / Stereo.rate))
            loudL[i] = s * 0.6
            quietL[i] = s * 0.15
        }
        let a = Stereo(l: loudL, r: loudL)
        let b = Stereo(l: quietL, r: quietL)

        let match = SoundCompareMix.matchGains(a: a, b: b)
        #expect(match.status.isMatched)
        let scaledA = SoundCompareMix.scaled(a, by: match.gainA)
        let scaledB = SoundCompareMix.scaled(b, by: match.gainB)
        let lufsA = Loudness.integrated(Loudness.kWeighted(scaledA))
        let lufsB = Loudness.integrated(Loudness.kWeighted(scaledB))
        #expect(abs(lufsA - lufsB) <= 0.5)
        #expect(Loudness.truePeak(scaledA).db <= -0.95)
        #expect(Loudness.truePeak(scaledB).db <= -0.95)

        // Short range (< 400 ms) falls back cleanly to Short-range match.
        let shortN = Int(0.15 * Stereo.rate)
        let shortA = Stereo(l: Array(loudL.prefix(shortN)), r: Array(loudL.prefix(shortN)))
        let shortB = Stereo(l: Array(quietL.prefix(shortN)), r: Array(quietL.prefix(shortN)))
        let shortMatch = SoundCompareMix.matchGains(a: shortA, b: shortB)
        if case .shortRange = shortMatch.status {
            // Expected
        } else {
            Issue.record("Expected shortRange match status for < 400ms buffer")
        }

        // Silent side produces Match unavailable.
        let silence = Stereo(count: count)
        let silentMatch = SoundCompareMix.matchGains(a: a, b: silence)
        #expect(!silentMatch.status.isMatched)
    }

    @Test @MainActor func timelineAIActionsFrameAccuratePromptAndDocumentWiring() throws {
        var scene = Scene(id: "launch", duration: 10)
        scene.fps = 29.97
        scene.rev = 17
        scene.soundIntensity = .balanced
        scene.markers = [Marker(name: "lock", t: 7.874541207874541)]
        var bed = AudioRef(src: "score.wav")
        bed.id = "score-rise"
        bed.role = "music"
        bed.offset = 2
        bed.length = 7
        scene.sounds = [bed]

        let box = try TempProject(scenes: [scene])
        defer { box.remove() }
        try writeToneWav(
            to: box.store.assetsURL.appendingPathComponent("score.wav"), freq: 220, duration: 8, amplitude: 0.2)

        var project = box.store.project
        var direction = AudioDirection()
        direction.perspective = .observer
        direction.space = .close
        project.audioDirection = direction
        try box.store.update(project: project)
        let doc = try EditorDocument(url: box.url)
        doc.setSoundStudioActive(true)
        #expect(doc.soundStudio.active)

        // Set exact half-open frame range [126, 236) at 29.97 fps.
        doc.setSoundRange(frames: 126, endExclusive: 236)
        let range = try #require(doc.soundStudio.range)
        #expect(range.startFrame == 126)
        #expect(range.endFrameExclusive == 236)
        #expect(abs(range.startSeconds - 126.0 / 29.97) < 1e-12)
        #expect(abs(range.endSeconds - 236.0 / 29.97) < 1e-12)

        let target = doc.makeSoundTimelineTarget(at: range.endSeconds, stem: .music, marker: scene.markers?.first)
        let composed = SoundTimelinePrompt.compose(action: .dropToSilence, target: target)

        #expect(composed.reference.contains("[Sound Studio · scene launch · rev "))
        #expect(composed.reference.contains("fps 29.97"))
        #expect(composed.reference.contains("range startFrame=126"))
        #expect(composed.reference.contains("endFrameExclusive=236"))
        #expect(composed.reference.contains("cut marker=lock"))
        #expect(composed.reference.contains("scope stems=music,ambience,sfx keep=voice"))
        #expect(composed.reference.contains("score-rise (music)"))
        #expect(composed.reference.contains("scene intensity=balanced"))

        // Drafting into doc.chat appends an annotation without clobbering existing draft text.
        doc.chat.draft = "leave the spoken line in"
        doc.draftSoundTimelineAction(.dropToSilence, target: target)
        #expect(doc.chat.draft == "leave the spoken line in")
        #expect(doc.chat.annotations.count == 1)
        #expect(doc.chat.composedText.contains("range startFrame=126"))
        #expect(doc.chat.composedText.contains("leave the spoken line in"))

        var crowded = target
        crowded.wholeScene = true
        crowded.selectedClipId = "motion"
        crowded.clips = (0..<9).map {
            .init(id: "score-\($0)", role: .music, status: "", start: 0, end: 10)
        }
        crowded.clips += [
            .init(id: "before", role: .sfx, status: "", start: 0, end: range.startSeconds),
            .init(id: "after", role: .sfx, status: "", start: range.endSeconds, end: 10),
            .init(id: "motion", role: .sfx, status: "", start: 5, end: 6),
        ]
        let movement = SoundTimelinePrompt.compose(action: .shapeMovement, target: crowded)
        #expect(movement.reference.contains("active clips: motion (sfx)"))
        #expect(movement.reference.contains("scope stems=sfx keep=music,voice,ambience selected=motion"))
        #expect(movement.reference.contains("(+2 more)"))
        #expect(!movement.reference.contains("before (sfx)"))
        #expect(!movement.reference.contains("after (sfx)"))
        #expect(movement.reference.contains("range startFrame=126"))
        #expect(movement.instruction.contains("outside the range unchanged"))
        let full = SoundTimelinePrompt.compose(action: .matchPicture, target: crowded)
        #expect(full.reference.contains("range startFrame=0"))
        #expect(full.reference.contains("endFrameExclusive=300"))
        #expect(full.reference.contains("wholeScene=true"))
        crowded.wholeScene = false
        crowded.range = nil
        let inferred = SoundTimelinePrompt.compose(action: .shapeMovement, target: crowded)
        #expect(inferred.reference.contains("motion (sfx)"))
        #expect(inferred.reference.contains("after (sfx)"))
        // The six-second preview backs up at scene end, so it includes the tail at 4.20s.
        #expect(inferred.reference.contains("range startFrame=120"))
        #expect(inferred.reference.contains("before (sfx)"))
        let match = SoundTimelinePrompt.compose(action: .matchPicture, target: target)
        #expect(match.reference.contains("scope stems=music,ambience,sfx keep=voice"))
        #expect(match.reference.contains("space=close"))
        #expect(match.reference.contains("perspective=observer"))
        #expect(match.reference.contains(AudioDirection.Perspective.observer.guidance))
        #expect(match.instruction.contains("audio_listen picture:true"))
        #expect(match.instruction.contains("Keep Voice untouched"))
        doc.draftSoundTimelineAction(.matchPicture, target: target)
        #expect(doc.soundStudio.comparison.baselineScene == doc.scene)
        let first = doc.soundStudio.comparison.baselineScene
        doc.setStemGain(.music, gain: 0.85)
        doc.draftSoundTimelineAction(.matchPicture)
        #expect(doc.soundStudio.comparison.baselineScene == first)
        doc.endSoundComparison()
        doc.undo()
        doc.clearSoundRange()
        let atEnd = doc.makeSoundTimelineTarget(at: scene.duration)
        let span = SoundTimelinePrompt.resolvedRange(for: .matchPicture, target: atEnd)
        #expect(span.endFrameExclusive == Int((scene.duration * 29.97).rounded()))
        #expect(span.endFrameExclusive - span.startFrame == 180)

        doc.draftSoundTimelineAction(.shapeMovement, target: atEnd)
        #expect(doc.soundStudio.range == span)
        #expect(doc.soundStudio.comparison.baselineScene == doc.scene)
        #expect(doc.chat.composedText.contains("Shape only Foley"))
        doc.setSoundCompareSide(.a)
        #expect(doc.chatNote().text.contains("Sound Studio comparison selected A"))
        #expect(doc.chatNote().text.contains("Sound Studio selection [\(span.startSeconds), \(span.endSeconds))"))
        doc.draftSoundTimelineAction(.shapeMovement, target: doc.makeSoundTimelineTarget(at: 0))
        #expect(doc.soundStudio.range == span)
        doc.endSoundComparison()
        doc.clearSoundRange()

        // Solo mutual exclusion between stem solo and clip solo.
        doc.toggleStemSolo(.music)
        #expect(doc.soundStudio.soloStem == .music)
        #expect(doc.soloSound == nil)
        doc.toggleClipSolo("score-rise")
        #expect(doc.soloSound == "score-rise")
        #expect(doc.soundStudio.soloStem == nil)

        // Single undo restores stem fader gesture.
        let beforeUndoCount = doc.undoStack.count
        doc.beginGesture()
        doc.setStemGain(.music, gain: 0.7)
        doc.setStemGain(.music, gain: 0.5)
        doc.endGesture()
        #expect(doc.undoStack.count == beforeUndoCount + 1)
        #expect(doc.stemMix(.music).gain == 0.5)
        doc.undo()
        #expect(doc.scene.stemMix == nil)
    }
}
