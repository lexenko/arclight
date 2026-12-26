import Accelerate
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension SoundBeethovenTests {
    // MARK: - 4. SoundArcCritic fixtures

    private func evaluate(
        _ arc: SoundArc, scene: Scene, assets: URL
    ) -> SoundArcCritic.Report {
        let rendered = SceneMix.render(scene, assets: assets)
        return SoundArcCritic.evaluate(arc: arc, scene: scene, rendered: rendered, assets: assets)
    }

    @Test func arcCriticDistinguishesMissingMutedHiddenClickAndAudibleMusic() async throws {
        try await offPool {
            let project = try TempProject("arcmusic")
            defer { project.remove() }
            let dir = project.url
            try writeStereo(
                toneStereo(220, amp: 0.2, seconds: 6, env: fadeEnvelope(6)), to: dir.appendingPathComponent("score.wav")
            )
            try writeStereo(
                toneStereo(220, amp: 0.2, seconds: 0.04, env: { _ in 1 }), to: dir.appendingPathComponent("click.wav"))
            let arc = SoundArc(music: "score", required: [.init(role: "music", from: 1.5, to: 6.5, minActive: 0.6)])

            // No music at all.
            let empty = Scene(id: "empty", duration: 8)
            let missing = evaluate(arc, scene: empty, assets: dir)
            #expect(missing.findings.count == 1)
            #expect(missing.findings.first?.kind == .music && missing.findings.first?.severity == .violation)
            #expect(missing.text.contains("missing") && missing.text.contains("no music clip"))
            #expect(missing.passes.isEmpty)

            // Muted clip.
            var muted = Scene(id: "muted", duration: 8)
            var m = AudioRef(src: "score.wav"); m.id = "body"; m.offset = 1; m.role = "music"; m.mute = true
            muted.sounds = [m]
            let mutedReport = evaluate(arc, scene: muted, assets: dir)
            #expect(mutedReport.findings.first?.detail.contains("muted") == true)
            #expect(mutedReport.findings.first?.culprits == ["body"])

            muted.sounds?[0].mute = nil
            muted.stemMix = ["music": SoundStemMix(mute: true)]
            let stemMuted = evaluate(arc, scene: muted, assets: dir)
            #expect(stemMuted.findings.first?.detail.contains("muted") == true)
            #expect(stemMuted.findings.first?.culprits == ["body"])

            // Hidden by sound intensity arrangement.
            var hidden = Scene(id: "hidden", duration: 8)
            hidden.soundIntensity = .sparse
            var h = AudioRef(src: "score.wav"); h.id = "body"; h.offset = 1; h.role = "music"
            h.minimumIntensity = .full
            hidden.sounds = [h]
            let hiddenReport = evaluate(arc, scene: hidden, assets: dir)
            #expect(hiddenReport.findings.first?.detail.contains("intensity") == true)
            #expect(hiddenReport.findings.first?.culprits == ["body"])

            // Missing file.
            var broken = Scene(id: "broken", duration: 8)
            var b = AudioRef(src: "gone.wav"); b.id = "body"; b.offset = 1; b.role = "music"
            broken.sounds = [b]
            let brokenReport = evaluate(arc, scene: broken, assets: dir)
            #expect(brokenReport.findings.first?.detail.contains("missing") == true)

            // A lone click labelled music is not sustained music.
            var click = Scene(id: "click", duration: 8)
            var c = AudioRef(src: "click.wav"); c.id = "tick"; c.offset = 2; c.role = "music"
            click.sounds = [c]
            let clickReport = evaluate(arc, scene: click, assets: dir)
            #expect(clickReport.findings.count == 1)
            #expect(clickReport.findings.first?.title.contains("brief click") == true)
            #expect(clickReport.findings.first?.culprits == ["tick"])

            // Sustained audible score (and a quiet subtle drone) pass.
            var good = Scene(id: "good", duration: 8)
            var g = AudioRef(src: "score.wav"); g.id = "body"; g.offset = 1; g.role = "music"
            good.sounds = [g]
            let goodReport = evaluate(arc, scene: good, assets: dir)
            #expect(goodReport.findings.isEmpty)
            #expect(goodReport.passes.contains { $0.contains("music present") && $0.contains("body") })

            try writeStereo(
                toneStereo(110, amp: 0.012, seconds: 6, env: fadeEnvelope(6)),
                to: dir.appendingPathComponent("subtle.wav"))
            var subtle = Scene(id: "subtle", duration: 8)
            var s = AudioRef(src: "subtle.wav"); s.id = "bed"; s.offset = 1; s.role = "music"
            subtle.sounds = [s]
            let subtleReport = evaluate(arc, scene: subtle, assets: dir)
            #expect(subtleReport.findings.isEmpty)
            #expect(subtleReport.passes.contains { $0.contains("music present") })
        }
    }

    @Test func arcCriticCatchesReverbTailLeaksAndRespectsSelectiveWithdrawal() async throws {
        try await offPool {
            let project = try TempProject("arcquiet")
            defer { project.remove() }
            let dir = project.url
            // Music that is loud until 3.0s, then leaks a decaying tail through the declared turn 3.0–4.0s.
            var leaking = Stereo(count: Int(4.2 * 48000))
            for i in 0..<leaking.count {
                let t = Double(i) / 48000
                let value: Double
                if t < 3.0 {
                    value = 0.4 * sin(2 * .pi * 220 * t)
                } else {
                    value = 0.22 * exp(-(t - 3.0) / 0.45) * sin(2 * .pi * 220 * t)
                }
                leaking.l[i] = Float(value)
                leaking.r[i] = Float(value)
            }
            try writeStereo(leaking, to: dir.appendingPathComponent("leak.wav"))
            // Clean music with a real fade to exact zero by 3.0s.
            var clean = Stereo(count: Int(4.2 * 48000))
            for i in 0..<clean.count {
                let t = Double(i) / 48000
                let gate: Double
                if t < 2.92 { gate = 1 } else if t < 3.0 { gate = 1 - (t - 2.92) / 0.08 } else { gate = 0 }
                let v = Float(0.4 * gate * sin(2 * .pi * 220 * t))
                clean.l[i] = v
                clean.r[i] = v
            }
            try writeStereo(clean, to: dir.appendingPathComponent("clean.wav"))
            // Quiet continuous world ambience under the music.
            let world = toneStereo(500, amp: 0.05, seconds: 6, env: fadeEnvelope(6))
            try writeStereo(world, to: dir.appendingPathComponent("world.wav"))

            let musicTurn = SoundArc.Turn(marker: "collapse", from: 3.0, to: 4.0, quiet: .music, depthDB: 24)
            let allTurn = SoundArc.Turn(marker: "collapse", from: 3.0, to: 4.0, quiet: .all, depthDB: 24)

            // Leaking tail: first gets caught with culprit id and dropped level.
            var leakScene = Scene(id: "leak", duration: 5)
            var l = AudioRef(src: "leak.wav"); l.id = "score"; l.offset = 0; l.role = "music"
            leakScene.sounds = [l]
            let leakReport = evaluate(SoundArc(turns: [musicTurn]), scene: leakScene, assets: dir)
            #expect(leakReport.findings.count == 1)
            let leakFinding = try #require(leakReport.findings.first)
            #expect(leakFinding.kind == .quiet && leakFinding.severity == .violation)
            #expect(leakFinding.title.contains("quiet.music") && leakFinding.title.contains("leaks"))
            #expect(leakFinding.detail.contains("first leak") && leakFinding.detail.contains("score"))
            #expect(leakFinding.culprits.contains("score"))
            #expect(leakFinding.action.contains("shorten") && leakFinding.compare != nil)
            #expect(leakReport.text.contains("arc scene: 1 obligation, 1 finding"))

            // Clean music with ambience: music withdrawal passes and reports surviving world;
            // the same mix honestly fails an all-silence demand.
            var cleanScene = Scene(id: "clean", duration: 5)
            var c = AudioRef(src: "clean.wav"); c.id = "score"; c.offset = 0; c.role = "music"
            var w = AudioRef(src: "world.wav"); w.id = "world"; w.offset = 0; w.role = "ambience"
            cleanScene.sounds = [c, w]
            let musicReport = evaluate(SoundArc(turns: [musicTurn]), scene: cleanScene, assets: dir)
            #expect(musicReport.findings.isEmpty)
            #expect(musicReport.passes.contains { $0.contains("quiet.music") && $0.contains("world continues") })
            let allReport = evaluate(SoundArc(turns: [allTurn]), scene: cleanScene, assets: dir)
            #expect(allReport.findings.count == 1)
            #expect(allReport.findings.first?.title.contains("quiet.all") == true)
            #expect(allReport.findings.first?.culprits.contains("world") == true)

            // Intentional total silence passes both music: "none" opt-out and an all-quiet turn.
            let silent = Scene(id: "silent", duration: 5)
            let silentReport = evaluate(
                SoundArc(music: "none", turns: [allTurn]), scene: silent, assets: dir)
            #expect(silentReport.findings.isEmpty)
            #expect(silentReport.passes.contains { $0.contains("opts out") })
            #expect(silentReport.passes.contains { $0.contains("quiet.all") && $0.contains("kept") })
        }
    }

    @Test func arcCriticFlagsSustainedForegroundMaskingAndClearsDisjointBands() async throws {
        try await offPool {
            let project = try TempProject("arcmask")
            defer { project.remove() }
            let dir = project.url
            let target = toneStereo(440, amp: 0.1, seconds: 3, offset: 0.5, env: fadeEnvelope(3))
            try writeStereo(target, to: dir.appendingPathComponent("stroke.wav"))
            try writeStereo(
                toneStereo(440, amp: 0.45, seconds: 4, env: fadeEnvelope(4)),
                to: dir.appendingPathComponent("colleague.wav"))
            try writeStereo(
                toneStereo(4200, amp: 0.45, seconds: 4, env: fadeEnvelope(4)), to: dir.appendingPathComponent("air.wav")
            )
            let arc = SoundArc(foreground: [.init(id: "stroke", from: 1.0, to: 3.0)])

            var masked = Scene(id: "masked", duration: 4)
            var t = AudioRef(src: "stroke.wav"); t.id = "stroke"; t.offset = 0.5; t.role = "sfx"
            var c = AudioRef(src: "colleague.wav"); c.id = "pad"; c.offset = 0; c.role = "music"
            masked.sounds = [t, c]
            let maskedReport = evaluate(arc, scene: masked, assets: dir)
            #expect(maskedReport.findings.count == 1)
            let finding = try #require(maskedReport.findings.first)
            #expect(finding.kind == .masking && finding.severity == .possible)
            #expect(finding.title.contains("masking risk") && finding.detail.contains("sustained"))
            #expect(finding.culprits.contains("pad"))
            #expect(finding.observed.contains("Δ") && finding.expected.contains("−6 dB"))
            #expect(maskedReport.text.contains("masking risk"))

            var clear = Scene(id: "clear", duration: 4)
            var t2 = AudioRef(src: "stroke.wav"); t2.id = "stroke"; t2.offset = 0.5; t2.role = "sfx"
            var c2 = AudioRef(src: "air.wav"); c2.id = "high"; c2.offset = 0; c2.role = "music"
            clear.sounds = [t2, c2]
            let clearReport = evaluate(arc, scene: clear, assets: dir)
            #expect(clearReport.findings.isEmpty)
            #expect(clearReport.passes.contains { $0.contains("clear") })

            // A muted target is reported unavailable, never given a gain verdict.
            var missing = Scene(id: "missing", duration: 4)
            var t3 = AudioRef(src: "stroke.wav"); t3.id = "stroke"; t3.offset = 0.5; t3.role = "sfx"; t3.mute = true
            missing.sounds = [t3]
            let missingReport = evaluate(arc, scene: missing, assets: dir)
            #expect(missingReport.findings.first?.severity == .unknown)
            #expect(missingReport.unavailable.contains { $0.contains("stroke") })
        }
    }

    @Test(.requiresMetal) func cutReviewRunsArcOnShortCutsAndBoundsLongSceneMemory() async throws {
        try await offPool {
            let project = try TempProject(
                "cutarc", scenes: [Scene(id: "short", duration: 2), Scene(id: "long", duration: 3600)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let review = try #require(server.tools.first { $0.name == "review_cut" })
            func read(_ id: String) throws -> String {
                try review.run(["scene": .string(id), "arc": ["music": "score"]])
                    .compactMap { $0["text"]?.string }.joined(separator: "\n")
            }
            let short = try read("short")
            #expect(short.contains("arc scene:") && short.contains("missing"))
            #expect(try read("long").contains("Sound arc unverified"))
        }
    }

    @Test func arcArgumentIsValidatedAndWiredIntoMixCheckAndCutReview() async throws {
        try await offPool {
            let project = try TempProject("arcwire", scenes: [Scene(id: "s", duration: 6)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let mix = try #require(server.tools.first { $0.name == "mix_check" })
            let review = try #require(server.tools.first { $0.name == "review_cut" })
            #expect(review.schema["properties"]?["arc"] != nil)
            #expect(mix.schema["properties"]?["arc"] != nil)
            let arc: JSONValue = [
                "music": "score",
                "required": [["role": "music", "from": 1, "to": 4, "minActive": 0.6]],
                "turns": [["from": 4.5, "to": 5.5, "quiet": "all", "depthDB": 24]],
                "foreground": [],
            ]
            // Empty scene still runs the critic before any empty-scene return.
            let output = try mix.run(["scene": "s", "arc": arc]).compactMap { $0["text"]?.string }.joined(
                separator: "\n")
            #expect(output.contains("arc scene: 2 obligations"))
            #expect(output.contains("missing") && output.contains("quiet.all"))
            // Joined with arc is allowed and verifies the joined timeline.
            let joined = try mix.run(["joined": true, "arc": arc]).compactMap { $0["text"]?.string }.joined(
                separator: "\n")
            #expect(joined.contains("Joined") && joined.contains("arc joined:"))
            #expect(joined.contains("missing"))
            // Malformed arc is rejected with a specific message.
            #expect(throws: (any Error).self) {
                try mix.run(["scene": "s", "arc": ["turns": [["from": 4, "to": 3, "quiet": "all"]]]])
            }
            #expect(throws: (any Error).self) {
                try mix.run(["scene": "s", "arc": ["turns": [["from": 1, "to": 2, "quiet": "everything"]]]])
            }
            #expect(throws: (any Error).self) {
                try mix.run(["scene": "s", "arc": ["turns": [["from": 1, "to": 2, "depthDB": 200]]]])
            }
            #expect(throws: (any Error).self) {
                try mix.run(["scenes": ["*"], "arc": arc])
            }
        }
    }
}
