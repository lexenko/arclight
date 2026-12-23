import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct SoundAuditTests: Sendable {
    private func sine(_ hz: Double, amp: Double, seconds: Double, env: (Double) -> Double = { _ in 1 }) -> Stereo {
        let n = Int(seconds * Stereo.rate)
        let x = (0..<n).map { i -> Float in
            let t = Double(i) / Stereo.rate
            return Float(sin(2 * .pi * hz * t) * amp * env(t))
        }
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

    private func fade(_ d: Double) -> (Double) -> Double { { min(1, $0 / 0.02) * min(1, (d - $0) / 0.02) } }

    @Test func crossSceneFlagsRepeatedEndingsCuesAndExtremePitch() async throws {
        try await offPool { try self.crossSceneBody() }
    }
    private func crossSceneBody() throws {
        let project = try TempProject("cross")
        defer { project.remove() }
        let dir = project.url
        try write(sine(700, amp: 0.4, seconds: 0.4, env: fade(0.4)), to: dir.appendingPathComponent("sting.wav"))
        try write(sine(900, amp: 0.4, seconds: 0.3, env: fade(0.3)), to: dir.appendingPathComponent("hit.wav"))

        var scenes: [Scene] = []
        for id in ["s1", "s2", "s3"] {
            var s = Scene(id: id, duration: 4)
            var sting = AudioRef(src: "sting.wav"); sting.id = "out"; sting.offset = 3.6
            s.sounds = [sting]
            scenes.append(s)
        }
        var hit1 = AudioRef(src: "hit.wav"); hit1.id = "h"; hit1.offset = 1
        scenes[0].sounds?.append(hit1)
        var hit2 = AudioRef(src: "hit.wav"); hit2.id = "h"; hit2.offset = 1; hit2.rate = 3
        scenes[1].sounds?.append(hit2)
        var hit3 = AudioRef(src: "hit.wav"); hit3.id = "h"; hit3.offset = 0.5; hit3.pitch = 14
        scenes[2].sounds?.append(hit3)

        let out = SoundAudit.crossScene(scenes, assets: dir).joined(separator: "\n")
        #expect(out.contains("'sting.wav' ends 3 scenes (s1, s2, s3)"))
        #expect(out.contains("'hit.wav' repeats in 3 scenes"))
        #expect(out.contains("pitched +14 semitones"))
        #expect(out.contains("rate 3"))

        var bed = Scene(id: "b", duration: 4)
        var music = AudioRef(src: "sting.wav"); music.id = "m"; music.offset = 0; music.length = 4
        bed.sounds = [music]
        #expect(SoundAudit.crossScene([bed], assets: dir).isEmpty)
        #expect(SoundAudit.crossScene([], assets: dir).isEmpty)
    }

    @Test func speechOverlapSpansTheWholeClip() async throws {
        try await offPool { try self.speechOverlapBody() }
    }
    private func speechOverlapBody() throws {
        let project = try TempProject("overlap")
        defer { project.remove() }
        let dir = project.url
        try write(
            sine(300, amp: 0.1, seconds: 4) { ($0 < 1 || ($0 >= 2 && $0 < 3)) ? 1 : 0 },
            to: dir.appendingPathComponent("voice.wav"))
        try write(
            sine(1500, amp: 0.06, seconds: 3, env: fade(3)), to: dir.appendingPathComponent("span.wav"))
        var shaped = sine(1500, amp: 1, seconds: 3, env: fade(3))
        for i in 0..<shaped.count {
            let t = Double(i) / Stereo.rate
            let g: Float = t < 2.55 ? 0.06 : 0.12
            shaped.l[i] *= g; shaped.r[i] *= g
        }
        try write(shaped, to: dir.appendingPathComponent("shaped.wav"))

        var s = Scene(id: "s", duration: 4)
        s.audio = AudioRef(src: "voice.wav")
        var span = AudioRef(src: "span.wav"); span.id = "span"; span.offset = 0.5
        s.sounds = [span]
        let report = MixReport.make(s, rendered: SceneMix.render(s, assets: dir))
        let row = try #require(report.rows.first { $0.id == "span" })
        #expect(abs(row.speechOverlap - 1.5) < 0.15, "overlap \(row.speechOverlap)")
        let d = try #require(row.overVoice)
        #expect(abs(d - -1.4) < 1.2, "overVoice \(d)")
        #expect(report.text.contains("over speech 1.5"))

        s.sounds?[0].duck = 9
        let ducked = MixReport.make(s, rendered: SceneMix.render(s, assets: dir))
        let drow = try #require(ducked.rows.first { $0.id == "span" })
        #expect(abs(drow.speechOverlap - 1.5) < 0.15 && drow.duck == 9)
        #expect(!ducked.warnings.contains { $0.contains("'span'") }, "\(ducked.warnings)")

        s.sounds = [
            {
                var r = AudioRef(src: "shaped.wav"); r.id = "shaped"; r.offset = 0.5; return r
            }()
        ]
        let shapedReport = MixReport.make(s, rendered: SceneMix.render(s, assets: dir))
        #expect(
            shapedReport.warnings.contains { $0.contains("'shaped'") && $0.contains("plays over speech") },
            "\(shapedReport.warnings)")
    }

    @Test func masteredLevelsAndPerClipClipping() async throws {
        try await offPool { try self.masteredBody() }
    }
    private func masteredBody() throws {
        let project = try TempProject("master")
        defer { project.remove() }
        let dir = project.url
        try write(sine(200, amp: 0.5, seconds: 2, env: fade(2)), to: dir.appendingPathComponent("hot.wav"))
        var s = Scene(id: "s", duration: 2)
        s.loudness = -16
        var hot = AudioRef(src: "hot.wav"); hot.id = "hot"; hot.gain = 2
        s.sounds = [hot]
        let report = MixReport.make(s, rendered: SceneMix.render(s, assets: dir))
        #expect(report.masterLimited && report.masterClippedSamples > 0)
        #expect(report.masterTarget == -16)
        #expect(abs((report.masteredLufs ?? 0) - -16) < 0.6, "mastered \(report.masteredLufs ?? 0)")
        #expect((report.masteredTruePeakDB ?? 0) <= -1.4)
        #expect(report.warnings.contains { $0.contains("'hot'") && $0.contains("clips on its own") })
        #expect(report.text.contains("mastered:") && report.text.contains("limiter engaged"))

        s.loudness = nil
        s.sounds?[0].gain = 0.1
        let quiet = MixReport.make(s, rendered: SceneMix.render(s, assets: dir))
        #expect(!quiet.masterLimited && quiet.masterTarget == nil)
        #expect(quiet.text.contains("no loudness target") && quiet.text.contains("no limiting needed"))
        #expect(!quiet.warnings.contains { $0.contains("clips on its own") })
    }

    @Test func placeHandlesRateReverseDuckMuteAndPostFXLevels() async throws {
        try await offPool { try self.placeFieldsBody() }
    }
    private func placeFieldsBody() throws {
        let project = try TempProject("placefx", scenes: [Scene(id: "s", duration: 6)])
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try write(sine(300, amp: 0.1, seconds: 6, env: fade(6)), to: assets.appendingPathComponent("voice.wav"))
        let server = MCPServer(projectPath: project.url.path)
        func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == name }!.run(args).compactMap { $0.object?["text"]?.string }.joined(
                separator: "\n")
        }
        _ = try run("scene_apply", ["scene": "s", "ops": [["op": "scene", "audio": ["src": "voice.wav"]]]])

        let out = try run(
            "sound_synth", ["preset": "pop", "scene": "s", "at": 1, "rate": 0.5, "duck": 9, "reverse": true])
        #expect(out.contains("measured:"))
        try project.store.reload()
        let slow = try #require(project.store.scene("s").sounds?.first { $0.offset == 1 })
        #expect(slow.rate == 0.5 && slow.duck == 9 && slow.reverse == true)
        let raw = SceneAudio.info(assets.appendingPathComponent(slow.src))?.duration ?? 0
        let played = SceneAudio.info(SceneAudio.url(slow, assets: assets))?.duration ?? 0
        #expect(abs(played - 2 * raw) < 0.05, "rate must stretch the played file: \(raw) → \(played)")

        let muted = try run("sound_synth", ["preset": "pop", "scene": "s", "at": 2, "id": "muted", "mute": true])
        #expect(muted.contains("placed muted"))
        try project.store.reload()
        #expect(try project.store.scene("s").sound("muted")?.mute == true)

        _ = try run("sound_synth", ["preset": "pop", "scene": "s", "at": 3, "id": "lp", "lowpass": 400, "level": -10])
        try project.store.reload()
        let lp = try #require(project.store.scene("s").sound("lp"))
        let g = try #require(lp.gain)
        let postFX = try AudioDescriptors.measure(SceneAudio.url(lp, assets: assets))
        let voiceLufs = try #require(Loudness.integrated(file: assets.appendingPathComponent("voice.wav")))
        let inMix = postFX.momentaryMax + 20 * log10(g)
        #expect(abs(inMix - (voiceLufs - 10)) < 0.7, "level must be computed post-FX: \(inMix) vs \(voiceLufs - 10)")
    }

    @Test func voReplacementIsNeverSilent() async throws {
        try await offPool { try self.voReplacementBody() }
    }
    private func voReplacementBody() throws {
        let project = try TempProject("vo", scenes: [Scene(id: "s", duration: 4)])
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try write(sine(300, amp: 0.1, seconds: 4, env: fade(4)), to: assets.appendingPathComponent("old.wav"))
        let server = MCPServer(projectPath: project.url.path)
        func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == name }!.run(args).compactMap { $0.object?["text"]?.string }.joined(
                separator: "\n")
        }
        _ = try run(
            "scene_apply", ["scene": "s", "ops": [["op": "scene", "audio": ["src": "old.wav", "offset": 0.5]]]])
        let out = try run("sound_synth", ["preset": "pop", "scene": "s", "as": "audio"])
        #expect(out.contains("WARNING") && out.contains("old.wav") && out.contains("Restore"))
        #expect(out.contains("\"offset\":0.5"))
        try project.store.reload()
        let newSrc = try #require(project.store.scene("s").audio?.src)
        #expect(
            newSrc != "old.wav" && FileManager.default.fileExists(atPath: assets.appendingPathComponent("old.wav").path)
        )
    }

    @Test func batchMixCheckIsFailureOnlyByDefault() async throws {
        try await offPool { try self.batchMixBody() }
    }
    private func batchMixBody() throws {
        let project = try TempProject("batch")
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try write(sine(300, amp: 0.1, seconds: 4, env: fade(4)), to: assets.appendingPathComponent("voice.wav"))
        try write(sine(1500, amp: 0.5, seconds: 0.4, env: fade(0.4)), to: assets.appendingPathComponent("hit.wav"))
        try write(sine(700, amp: 0.4, seconds: 0.4, env: fade(0.4)), to: assets.appendingPathComponent("sting.wav"))

        var clean = Scene(id: "clean", duration: 4)
        clean.audio = AudioRef(src: "voice.wav")
        var stingA = AudioRef(src: "sting.wav"); stingA.id = "out"; stingA.offset = 3.6; stingA.gain = 0.05
        clean.sounds = [stingA]
        var bad = Scene(id: "bad", duration: 4)
        bad.audio = AudioRef(src: "voice.wav")
        var loud = AudioRef(src: "hit.wav"); loud.id = "loud"; loud.offset = 1.6; loud.gain = 2
        var stingB = AudioRef(src: "sting.wav"); stingB.id = "out"; stingB.offset = 3.6; stingB.gain = 0.05
        bad.sounds = [loud, stingB]
        let silent = Scene(id: "silent", duration: 4)
        for s in [clean, bad, silent] { try project.store.save(scene: s) }

        let server = MCPServer(projectPath: project.url.path)
        func run(_ args: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == "mix_check" }!.run(args).compactMap { $0.object?["text"]?.string }
                .joined(separator: "\n")
        }
        let compact = try run(["scenes": ["*"]])
        #expect(compact.contains("3 scenes — 1 with problems, 2 clean"))
        #expect(compact.contains("bad rev") && compact.contains("  ! "))
        #expect(compact.contains("clean: clean, silent"))
        #expect(!compact.contains("clips (post-FX"))
        #expect(compact.contains("across scenes:") && compact.contains("'sting.wav' ends 2 scenes"))

        let full = try run(["scenes": ["*"], "full": true])
        #expect(full.contains("clips (post-FX") && full.contains("mastered:"))

        let one = try run(["scenes": ["clean"]])
        #expect(one.contains("1 scenes — 0 with problems") && !one.contains("across scenes:"))
        #expect(throws: (any Error).self) { try run(["scenes": ["nope"]]) }
        #expect(throws: (any Error).self) { try run(["scenes": ["*"], "image": true]) }
        #expect(throws: (any Error).self) { try run([:]) }

        #expect(throws: (any Error).self) { try run(["scenes": ["*"], "from": 5]) }
        let withoutTail = try run(["joined": true])
        #expect(withoutTail.contains("12.00s") && withoutTail.contains("LUFS") && withoutTail.contains("dBTP"))
        #expect(throws: (any Error).self) { try run(["joined": true, "scene": "bad"]) }
        let update = try #require(server.tools.first { $0.name == "project_update" })
        _ = try update.run(["soundtrack": [["src": "hit.wav", "role": "sfx"]], "soundTail": 0.5])
        let result = try run(["joined": true])
        #expect(result.contains("12.50s") && result.contains("LUFS") && result.contains("dBTP"))
        let single = try run(["scene": "bad"])
        #expect(single.contains("LUFS integrated") && single.contains("clips (post-FX"))
    }

    @Test func audioAuditChecksCueFitAndSaysItCannotListen() async throws {
        try await offPool { try self.auditBody() }
    }
    private func auditBody() throws {
        let project = try TempProject("audit")
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try write(sine(300, amp: 0.1, seconds: 4, env: fade(4)), to: assets.appendingPathComponent("voice.wav"))
        try write(sine(1500, amp: 0.5, seconds: 0.4, env: fade(0.4)), to: assets.appendingPathComponent("hit.wav"))
        var s = Scene(id: "s", duration: 4)
        s.audio = AudioRef(src: "voice.wav")
        s.markers = [Marker(name: "event", t: 1)]
        var loud = AudioRef(src: "hit.wav"); loud.id = "loud"; loud.offset = 2.5; loud.gain = 2
        s.sounds = [loud]
        try project.store.save(scene: s)
        var clean = Scene(id: "ok", duration: 4)
        clean.audio = AudioRef(src: "voice.wav")
        try project.store.save(scene: clean)

        let server = MCPServer(projectPath: project.url.path)
        func run(_ args: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == "audio_audit" }!.run(args).compactMap { $0.object?["text"]?.string }
                .joined(separator: "\n")
        }
        let out = try run([:])
        #expect(out.contains("not a listening pass") && out.contains("confirm taste by ear"))
        #expect(out.contains("s rev") && out.contains("  ! ") && out.contains("competes"))
        #expect(out.contains("  ? ") && out.contains("no event marker within 0.5s"))
        #expect(out.contains("clean: ok"))
        let scoped = try run(["scene": "ok"])
        #expect(scoped.contains("1 scenes") && scoped.contains("no problems measured"))
        let empty = try TempProject("audit-empty")
        defer { empty.remove() }
        let server2 = MCPServer(projectPath: empty.url.path)
        let none = try server2.tools.first { $0.name == "audio_audit" }!.run([:])
            .compactMap { $0.object?["text"]?.string }.joined()
        #expect(none.contains("no scenes"))
    }

    @Test func placementSuggestionsAreNondestructive() async throws {
        try await offPool { try self.suggestionsBody() }
    }
    private func suggestionsBody() throws {
        var late = Stereo(count: 9600)
        let body = sine(500, amp: 0.5, seconds: 0.3, env: fade(0.3))
        late.l += body.l; late.r += body.r
        let d = AudioDescriptors.measure(late)
        let sug = SoundAudit.suggestions(d, fields: [:], refLufs: -20, isMusic: false)
        #expect(sug.contains { $0.contains("trim 0.2") })
        #expect(sug.contains { $0.contains("level:-10") })
        let given = SoundAudit.suggestions(
            d, fields: ["trim": .number(0.2), "gain": .number(0.5)], refLufs: -20, isMusic: false)
        #expect(!given.contains { $0.contains("trim") || $0.contains("level:-10") })

        let harsh = AudioDescriptors.measure(sine(4000, amp: 0.5, seconds: 1))
        #expect(
            SoundAudit.suggestions(harsh, fields: [:], refLufs: -20, isMusic: false).contains {
                $0.contains("lowpass")
            })
        #expect(
            SoundAudit.suggestions(harsh, fields: ["lowpass": .number(8000)], refLufs: -20, isMusic: false).contains {
                $0.contains("lowpass")
            } == false)
        let music = SoundAudit.suggestions(harsh, fields: [:], refLufs: -20, isMusic: true)
        #expect(music.contains { $0.contains("duck 8–12") } && !music.contains { $0.contains("level:-10") })

        let project = try TempProject("sug", scenes: [Scene(id: "s", duration: 4)])
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try write(sine(300, amp: 0.1, seconds: 4, env: fade(4)), to: assets.appendingPathComponent("voice.wav"))
        let server = MCPServer(projectPath: project.url.path)
        func run(_ name: String, _ args: [String: JSONValue]) throws -> String {
            try server.tools.first { $0.name == name }!.run(args).compactMap { $0.object?["text"]?.string }.joined(
                separator: "\n")
        }
        _ = try run("scene_apply", ["scene": "s", "ops": [["op": "scene", "audio": ["src": "voice.wav"]]]])
        let out = try run("sound_synth", ["preset": "pop", "scene": "s", "at": 1])
        #expect(out.contains("suggestions (not applied):") && out.contains("level:-10"))
        try project.store.reload()
        let placed = try #require(project.store.scene("s").sounds?.first)
        #expect(placed.gain == nil && placed.trim == nil)
    }
}

extension SoundAuditTests {
    @Test func shortAccentsAreComparedToSimultaneousSpeechWithoutFlaggingBeds() {
        var scene = Scene(id: "demo", duration: 4)
        scene.audio = AudioRef(src: "guide.wav")
        scene.audio?.role = "voice"
        let rows = [-28.0, -30, -38].enumerated().map { index, level in
            MixReport.Row(
                id: "cue-\(index)", src: "tap.wav", from: 0.1, to: 0.3, peakAt: 0.2, level: level, rest: -13,
                reference: -13, isReference: false, speechOverlap: 0.2)
        }
        scene.sounds = rows.map { row in
            var sound = AudioRef(src: row.src)
            sound.id = row.id
            sound.role = row.id == "cue-2" ? "ambience" : "sfx"
            return sound
        }
        let note = SoundAudit.quietAccent(scene, rows: rows)
        #expect(note?.contains("cue-1") == true && note?.contains("17 dB") == true)
        var gap = rows[1]
        gap.reference = nil
        #expect(SoundAudit.quietAccent(scene, rows: [gap]) == nil)
        scene.audio?.role = "music"
        #expect(SoundAudit.quietAccent(scene, rows: rows) == nil)
    }
}
