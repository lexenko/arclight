import Foundation
import Testing

@testable import ArclightCore

struct ScorePassageTests {
    private func scene(_ times: [Double]) -> Scene {
        var scene = Scene(id: "s", duration: 14)
        scene.nodes = times.enumerated().map { i, t in
            var n = Node(id: "n\(i)", type: "shape")
            n.start = t
            return n
        }
        return scene
    }

    @Test func authoredTurnsRespectLocalTimeAndVisibility() {
        var sc = scene([1, 2])
        sc.nodes[0].type = "group"
        sc.nodes[1].parent = sc.nodes[0].id
        sc.nodes[1].props["scale"] = .keys(
            [0.2, 1.0, 0.6, 1.7, 0.4].enumerated().map {
                Keyframe(t: Double($0.offset), v: .number($0.element))
            })
        #expect(ScorePassage.turns(sc, fps: 30).first?.times == [3, 4, 5])
        sc.nodes[0].end = 4.5
        #expect(ScorePassage.turns(sc, fps: 30).first?.times == [3, 4])
        sc.nodes[0].end = 3.9
        #expect(ScorePassage.turns(sc, fps: 30).first?.times == [3])
        sc.nodes[0].end = 2.9
        #expect(ScorePassage.turns(sc, fps: 30).isEmpty)
        sc.nodes[0].end = 12
        sc.nodes[0].props["step"] = .value(3)
        #expect(ScorePassage.turns(sc, fps: 30).isEmpty)
        sc.nodes[0].props["step"] = nil
        sc.nodes[1].props["scale"] = .keys(
            [1.0, 1.01, 1.0, 1.01].enumerated().map {
                Keyframe(t: Double($0.offset), v: .number($0.element))
            })
        #expect(ScorePassage.turns(sc, fps: 30).isEmpty)
    }

    @Test func continuousTurnsOnly() {
        var sc = scene([0])
        for held in [1, 2, 3] {
            sc.nodes[0].props["x"] = .keys(
                [0.0, 80, 0].enumerated().map {
                    Keyframe(t: Double($0.offset), v: .number($0.element), ease: $0.offset == held ? .hold : nil)
                })
            #expect(ScorePassage.turns(sc, fps: 30).count == (held == 3 ? 1 : 0))
        }
        sc.nodes[0].props["x"] = nil
        for last in [0.5, 1.5] {
            sc.nodes[0].props["scale"] = .keys(
                [0.5, 1, last].enumerated().map {
                    Keyframe(t: Double($0.offset), v: .array([.number($0.element), .number(3 - Double($0.offset))]))
                })
            #expect(ScorePassage.turns(sc, fps: 30).count == (last == 0.5 ? 1 : 0))
        }
    }

    @Test func adviceUsesOnlyDisplayedGroups() {
        var sc = scene([0, 0, 0, 0])
        sc.nodes[0].type = "group"
        for i in 1...3 {
            sc.nodes[i].parent = i == 3 ? nil : "n0"
            for axis in ["x", "y"] {
                sc.nodes[i].props[axis] = .keys(
                    [0.0, 80, 0].enumerated().map {
                        Keyframe(t: Double($0.offset + 4 - i), v: .number($0.element))
                    })
            }
        }
        let motion = ScorePassage.turns(sc, fps: 30)
        #expect(motion.count == 6)
        #expect(motion.first?.owner == "n0")
        #expect(!ScorePassage.motionAdvice(motion).contains("secondary movement"))
        #expect(ScorePassage.motionAdvice(Array(motion.suffix(4))).contains("secondary movement"))
    }

    @Test func layersAreNotEvents() {
        let sc = scene([0, 1, 1, 1.01, 1.02, 2, 3, 4])
        let entries = ScorePassage.entrances(sc, fps: 30)
        #expect(entries.count == 5)
        #expect(ScorePassage.burst(entries) == nil)
        #expect(ScorePassage.burst([1.7, 1.9, 2.1, 2.25, 2.45, 7]) == 1.7)
    }

    @Test func overlappingPassageClipsUseSceneAndSourceOffsets() throws {
        let scene = scene([3, 3.2, 3.4, 3.7])
        let half = Int(Stereo.rate / 2)
        let on = [Float](repeating: 0.25, count: half)
        let off = [Float](repeating: 0, count: half)
        var ref = AudioRef(src: "a.wav")
        ref.role = "music"
        ref.offset = 0.5
        let leading = try #require(SceneMix.stem(ref, file: Stereo(l: off + on + on, r: off + on + on), duration: 14))
        ref.offset = 1.5
        let inverse = on.map { -$0 }
        let trailing = try #require(SceneMix.stem(ref, file: Stereo(l: inverse + off, r: inverse + on), duration: 14))
        let mix = SceneMix.Rendered(stems: [leading, trailing], mix: Stereo(count: 0), missing: [])
        let passage = try #require(ScorePassage.review(scene, fps: 30, rendered: mix))
        // The second half of the first second cancels. The next half is right only.
        #expect(passage.text.contains("score RMS dBFS -15/-18/silent"))
    }

    @Test func scorelessMotionReviewsPhysicalSoundWithoutInventingMusic() throws {
        var shot = scene([0])
        shot.nodes[0].props["x"] = .keys(
            [0.0, 150, 30, 170].enumerated().map {
                Keyframe(t: Double($0.offset) * 2, v: .number($0.element))
            })
        let signal = Stereo(
            l: Array(repeating: 0.25, count: Int(Stereo.rate)), r: Array(repeating: 0.25, count: Int(Stereo.rate)))
        var fx = try #require(SceneMix.stem(AudioRef(src: "hand.wav"), file: signal, duration: 14))
        var mix = SceneMix.Rendered(stems: [fx], mix: signal, missing: [])
        let action = try #require(ScorePassage.review(shot, fps: 30, rendered: mix))
        #expect(action.sampleTimes.contains(2))
        #expect(action.sampleTimes.contains(4))
        #expect(action.text.contains("Foley RMS dBFS -12/silent"))
        #expect(!action.text.contains("score"))
        #expect(!action.text.contains("note start"))
        #expect(!action.text.contains("lead phrase"))
        fx.ref.role = "ambience"
        mix.stems.append(fx)
        let layered = try #require(ScorePassage.review(shot, fps: 30, rendered: mix))
        #expect(layered.text.contains("Ambience RMS dBFS -12/silent"))
        #expect(layered.text.contains("Foley RMS"))
        mix.stems = [fx]
        let air = try #require(ScorePassage.review(shot, fps: 30, rendered: mix))
        #expect(!air.text.contains("Foley"))
        fx.ref.role = nil
        fx.isReference = true
        mix.stems = [fx]
        #expect(ScorePassage.review(shot, fps: 30, rendered: mix) == nil)
        mix.stems = []
        #expect(ScorePassage.review(shot, fps: 30, rendered: mix) == nil)
    }

    @Test func separateScoreFromFoleyAndInspectTheRelease() throws {
        let sc = scene([3, 3.2, 3.4, 3.7, 4.1])
        var music = AudioRef(src: "a.wav")
        music.role = "music"
        music.phrase = SoundPhrase(voice: "felt", bpm: 120, notes: [[0, 55, -20], [0, 60, -18], [1, 62, -19]])
        music.offset = 3
        let audio = Stereo(
            l: Array(repeating: 0.25, count: Int(Stereo.rate)), r: Array(repeating: 0.25, count: Int(Stereo.rate)))
        var stem = try #require(SceneMix.stem(music, file: audio, duration: 14))
        var mix = SceneMix.Rendered(stems: [stem], mix: audio, missing: [])
        let report = try #require(ScorePassage.review(sc, fps: 30, rendered: mix))
        #expect(report.sampleTimes.count == 9)
        #expect(report.sampleTimes.last == 6.766666666666667)
        #expect(report.text.contains("1.00–7.00s"))
        #expect(report.text.contains("entrances 0/0/4/1"))
        #expect(report.text.contains("written note starts 0/0/2/0"))
        #expect(report.text.contains("8.00–14.00s"))
        #expect(report.text.contains("silent/silent/-12/silent"))
        #expect(!report.text.contains("Foley RMS"))
        var fx = stem
        fx.ref.role = nil
        fx.start = Int(Stereo.rate)
        fx.audio = Stereo(count: Int(6 * Stereo.rate))
        for i in 0..<Int(Stereo.rate) {
            fx.audio.l[i] = 0.25
            fx.audio.r[i] = 0.25
            fx.audio.l[i + Int(4 * Stereo.rate)] = 0.125
            fx.audio.r[i + Int(4 * Stereo.rate)] = 0.125
        }
        mix.stems = [stem, fx]
        let gap = try #require(ScorePassage.review(sc, fps: 30, rendered: mix))
        #expect(gap.text.contains("Foley RMS dBFS -12/silent/silent/silent/-18/silent"))
        fx.isReference = true
        mix.stems = [stem, fx]
        #expect(ScorePassage.review(sc, fps: 30, rendered: mix)?.text.contains("Foley RMS") == false)
        mix.stems = [stem]
        var single = scene([0])
        single.nodes[0].props["x"] = .keys(
            [0.0, 100, 20, 200, 10].enumerated().map {
                Keyframe(t: Double($0.offset) * 2, v: .number($0.element))
            })
        let movement = try #require(ScorePassage.review(single, fps: 30, rendered: mix))
        #expect(movement.text.contains("n0.x 2.00/4.00/6.00"))
        #expect(movement.sampleTimes.count <= 9)
        #expect(movement.sampleTimes.contains(6))
        #expect(movement.sampleTimes.contains(4))
        #expect(movement.sampleTimes.contains(2))
        stem.ref.phrase = nil
        mix.stems = [stem]
        let recorded = try #require(ScorePassage.review(sc, fps: 30, rendered: mix))
        #expect(!recorded.text.contains("written note starts"))
        stem.ref.role = "sfx"
        mix.stems = [stem]
        #expect(ScorePassage.review(sc, fps: 30, rendered: mix) == nil)
    }
}

extension ScorePassageTests {
    @Test func sustainedBalanceChangesAreListeningQuestions() {
        func level(_ value: Float, count: Int = 100) -> ScorePassage.Level {
            var audio = Stereo(count: 100)
            for i in 0..<count { audio.l[i] = value; audio.r[i] = value }
            return ScorePassage.Level(audio)
        }
        let quiet = level(0), bed = level(0.05), soft = level(0.01), hit = level(0.7, count: 10)
        let music = Array(repeating: level(0.2), count: 4)
        func cue(_ fx: [ScorePassage.Level]) -> String? { ScorePassage.balanceCue(start: 3, score: music, effects: fx) }
        #expect(cue([bed, bed, quiet, bed])?.contains("5.00–6.00s") == true)
        #expect(cue([bed, bed, soft, soft])?.contains("relative to the score") == true)
        #expect(cue([hit, hit, quiet, hit]) == nil)
        #expect(cue([bed, bed, quiet, quiet]) == nil)
        #expect(cue([bed, bed, soft, bed]) == nil)
        #expect(
            ScorePassage.balanceCue(start: 3, score: [bed, bed, soft, soft], effects: [bed, bed, soft, soft]) == nil)
    }
}
