import AVFoundation
import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct ProjectSoundTests {
    private func sine(_ hz: Double, amp: Double, seconds: Double) -> Stereo {
        let n = Int(seconds * Stereo.rate)
        let x = (0..<n).map { Float(sin(2 * .pi * hz * Double($0) / Stereo.rate) * amp) }
        return Stereo(l: x, r: x)
    }

    private func write(_ s: Stereo, to url: URL) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: Stereo.rate, channels: 2)!
        let f = try AVAudioFile(forWriting: url, settings: fmt.settings)
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(s.count))!
        buf.frameLength = AVAudioFrameCount(s.count)
        for i in 0..<s.count { buf.floatChannelData![0][i] = s.l[i]; buf.floatChannelData![1][i] = s.r[i] }
        try f.write(from: buf)
    }

    private func peak(_ x: [Float], _ range: Range<Int>) -> Float {
        let r = range.clamped(to: 0..<x.count)
        return r.map { abs(x[$0]) }.max() ?? 0
    }

    @Test func clipFXParsesEQWidthAndAutomation() throws {
        var a = AudioRef(src: "x.wav")
        #expect(ClipFX(a) == nil)
        a.eq = [3, -2, 4]; a.width = 1.6; a.automation = [[0, 1], [1, 0.5], [2, 1]]
        let fx = try #require(ClipFX(a))
        #expect(fx.eq == [3, -2, 4])
        #expect(fx.width == 1.6)
        #expect(fx.automation.map { $0.0 } == [0, 1, 2])
        #expect(fx.automationGain(at: 0.5) == 0.75)
        #expect(fx.automationGain(at: -1) == 1)
        #expect(fx.automationGain(at: 5) == 1)

        a.eq = [99, -99, 0]; a.width = 9; a.automation = [[-1, 50]]
        let clamped = try #require(ClipFX(a))
        #expect(clamped.eq == [24, -24, 0])
        #expect(clamped.width == 2)
        #expect(clamped.automation.elementsEqual([(0.0, 8.0)], by: ==))

        var none = AudioRef(src: "x.wav")
        none.eq = [0, 0, 0]; none.width = 1; none.automation = []
        #expect(ClipFX(none) == nil)
    }

    @Test func clipFXWidthCollapsesAndExpandsTheStereoImage() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fxwidth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let n = Int(0.5 * Stereo.rate)
        var l: [Float] = [], r: [Float] = []
        for i in 0..<n {
            let v = Float(sin(2 * .pi * 440 * Double(i) / Stereo.rate) * 0.5)
            l.append(v); r.append(-v)
        }
        let src = dir.appendingPathComponent("side.wav")
        try write(Stereo(l: l, r: r), to: src)

        var ref = AudioRef(src: src.path)
        ref.width = 0
        let monoOut = dir.appendingPathComponent("mono.caf")
        try #require(ClipFX(ref)).render(src, to: monoOut)
        #expect(try Stereo.read(monoOut).peak < 1e-3)

        ref.width = 2
        let wideOut = dir.appendingPathComponent("wide.caf")
        try #require(ClipFX(ref)).render(src, to: wideOut)
        #expect(try Stereo.read(wideOut).peak > 0.9)
    }

    @Test func clipFXAutomationFadesTheProcessedCopy() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fxauto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("tone.wav")
        try write(sine(440, amp: 0.5, seconds: 0.5), to: src)
        var ref = AudioRef(src: src.path)
        ref.automation = [[0, 1], [0.25, 0]]
        let out = dir.appendingPathComponent("auto.caf")
        try #require(ClipFX(ref)).render(src, to: out)
        let s = try Stereo.read(out)
        #expect(peak(s.l, 0..<Int(0.1 * Stereo.rate)) > 0.4)
        #expect(peak(s.l, Int(0.4 * Stereo.rate)..<s.count) < 1e-3)
    }

    @Test func planIsOptInAndFiltersMutedClips() {
        var p = Project(name: "p")
        #expect(ProjectSound.plan(p).enabled == false)
        p.soundTail = 1.5
        #expect(ProjectSound.plan(p).enabled == true)
        #expect(ProjectSound.plan(p).tail == 1.5)
        p.soundTail = nil
        var music = AudioRef(src: "m.wav"); music.role = "music"
        var muted = AudioRef(src: "x.wav"); muted.mute = true
        let empty = AudioRef(src: "")
        p.soundtrack = [music, muted, empty]
        let plan = ProjectSound.plan(p)
        #expect(plan.enabled == true)
        #expect(plan.soundtrack.count == 1 && plan.soundtrack[0].src == "m.wav")
        #expect(ProjectSound.roleGain("music") < ProjectSound.roleGain("voice"))
        #expect(ProjectSound.roleGain("ambience") < ProjectSound.roleGain("sfx"))
    }

    @Test func joinedReturnsNilWhenNothingIsAudible() {
        let silent = Scene(id: "s", duration: 1)
        #expect(
            ProjectSound.joined(scenes: [silent], counts: [30], fps: 30, project: Project(name: "p"), assets: nil)
                == nil)
        var tail = Project(name: "p"); tail.soundTail = 1
        #expect(ProjectSound.joined(scenes: [silent], counts: [30], fps: 30, project: tail, assets: nil) == nil)
    }

    @Test func joinedMixExtendsTailsAndPlacesSoundtrack() throws {
        let tp = try TempProject("psound")
        defer { tp.remove() }
        let dir = tp.url
        try write(sine(300, amp: 0.4, seconds: 2), to: dir.appendingPathComponent("a.wav"))
        try write(sine(500, amp: 0.4, seconds: 2), to: dir.appendingPathComponent("b.wav"))
        try write(sine(200, amp: 0.3, seconds: 3), to: dir.appendingPathComponent("music.wav"))
        var s1 = Scene(id: "s1", duration: 1); s1.audio = AudioRef(src: "a.wav")
        var s2 = Scene(id: "s2", duration: 1); s2.audio = AudioRef(src: "b.wav")
        var p = Project(name: "p"); p.soundTail = 0.5
        var music = AudioRef(src: "music.wav"); music.role = "music"; music.offset = 1
        p.soundtrack = [music]

        let mix = try #require(
            ProjectSound.joined(scenes: [s1, s2], counts: [30, 30], fps: 30, project: p, assets: dir))
        #expect(abs(mix.duration - 2.5) < 0.02)
        // Scene audio rings past the 2s video end into the opt-in tail.
        #expect(peak(mix.l, Int(2.05 * Stereo.rate)..<Int(2.3 * Stereo.rate)) > 0.01)
        // The tail fades to silence at its end rather than cutting off.
        #expect(peak(mix.l, (mix.count - 240)..<mix.count) < 0.02)
        // The 1s boundary is smoothed: no full-scale sample jump at the cut.
        let lo = Int(0.98 * Stereo.rate), hi = Int(1.02 * Stereo.rate)
        var jump: Float = 0
        for i in (lo + 1)..<hi { jump = max(jump, abs(mix.l[i] - mix.l[i - 1])) }
        #expect(jump < 0.1)
        // Soundtrack music sits under the scene audio (role gain default < 1).
        #expect(ProjectSound.roleGain(music.role) == 0.6)
    }

    @Test func tonalPresetsVaryWithSeedButRepeat() {
        for p in [SoundSynth.Preset.ding, .bell, .bloop, .pop, .pad] {
            let a = SoundSynth.render(p, seed: 7)
            let b = SoundSynth.render(p, seed: 7)
            let c = SoundSynth.render(p, seed: 8)
            #expect(a == b, "\(p) repeats for a fixed seed")
            #expect(a != c, "\(p) varies across seeds")
            #expect(a.allSatisfy { $0.isFinite }, "\(p) stays finite")
        }
    }

    @Test func bandlimitedSawStaysBounded() {
        for f in [110.0, 880, 3520, 7040] {
            let dt = f / SoundSynth.sampleRate
            var ph = 0.0
            for _ in 0..<4800 {
                ph += dt
                let v = SoundSynth.blSaw(ph, dt)
                #expect(v.isFinite && abs(v) < 1.5)
            }
        }
    }
}
