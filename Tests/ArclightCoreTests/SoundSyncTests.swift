import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct SoundSyncTests: Sendable {
    private func hitFile(
        seconds: Double = 2.0, hits: [Double], hz: Double = 900, amp: Float = 0.7, decay: Double = 26
    ) -> Stereo {
        let rate = Stereo.rate
        let n = Int(seconds * rate)
        var l = [Float](repeating: 0, count: n)
        var r = [Float](repeating: 0, count: n)
        let length = Int(0.18 * rate)
        for hit in hits {
            let start = Int((hit * rate).rounded())
            for i in 0..<length where start + i >= 0 && start + i < n {
                let t = Double(i) / rate
                let env = min(1, t / 0.0005) * exp(-t * decay)
                let v = Float(sin(2 * .pi * hz * t) * env) * amp
                l[start + i] += v
                r[start + i] += v
            }
        }
        return Stereo(l: l, r: r)
    }

    private func steadyTone(seconds: Double = 1.0, hz: Double = 330, amp: Float = 0.4) -> Stereo {
        let n = Int(seconds * Stereo.rate)
        let x = (0..<n).map { Float(sin(2 * .pi * hz * Double($0) / Stereo.rate)) * amp }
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

    private func makeProject(
        label: String, duration: Double, sounds: [AudioRef], files: [String: Stereo],
        extra: (inout Scene) -> Void = { _ in }
    ) throws -> (TempProject, MCPServer) {
        var scene = Scene(id: "s", duration: duration)
        scene.sounds = sounds
        extra(&scene)
        let project = try TempProject(label, scenes: [scene])
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        for (name, audio) in files { try write(audio, to: assets.appendingPathComponent(name)) }
        return (project, MCPServer(projectPath: project.url.path))
    }

    private func runMix(_ server: MCPServer, _ args: [String: JSONValue]) throws -> String {
        try server.tools.first { $0.name == "mix_check" }!.run(args).compactMap { $0.object?["text"]?.string }
            .joined(separator: "\n")
    }

    @Test func reportsSignedLagAndMatchesOneToOne() async throws {
        try await offPool { try self.lagBody() }
    }
    private func lagBody() throws {
        var ref = AudioRef(src: "steps.wav")
        ref.id = "steps"
        ref.offset = 0.5
        let (project, server) = try makeProject(
            label: "sync-lag", duration: 3, sounds: [ref],
            files: ["steps.wav": hitFile(seconds: 2, hits: [0.1, 0.4, 0.7])])
        defer { project.remove() }
        let out = try runMix(
            server,
            [
                "scene": "s",
                "sync": [
                    "times": [0.57, 0.9, 1.26], "ids": ["steps"], "toleranceMs": 65,
                ],
            ])
        #expect(out.contains("sync:"))
        let report = try SoundSyncMeasure.evaluate(
            SoundSync(times: [0.57, 0.9, 1.26], ids: ["steps"], toleranceMs: 65), scene: try project.store.scene("s"),
            rendered: SceneMix.render(try project.store.scene("s"), assets: project.store.assetsURL))
        #expect(report.contacts.count == 3 && report.extraAttacks.isEmpty)
        let deltas = report.contacts.compactMap(\.deltaMs)
        #expect(deltas.count == 3)
        #expect(abs(deltas[0] - 30) <= 2 && abs(deltas[1]) <= 2 && abs(deltas[2] + 60) <= 2, "\(deltas)")
        #expect(out.contains("within tolerance") && out.contains("+30 ms") && out.contains("-60 ms"))
        #expect(out.contains("sync result: ok"))
    }

    @Test func flagsMissingAlternatingSteps() async throws {
        try await offPool { try self.missingStepsBody() }
    }
    private func missingStepsBody() throws {
        var left = AudioRef(src: "left.wav")
        left.id = "left"
        left.offset = 0.5
        var right = AudioRef(src: "right.wav")
        right.id = "right"
        right.offset = 0.8
        let (project, server) = try makeProject(
            label: "sync-missing", duration: 3, sounds: [left, right],
            files: [
                "left.wav": hitFile(seconds: 2, hits: [0.1, 0.7, 1.3]),
                "right.wav": hitFile(seconds: 1, hits: [0.1]),
            ])
        defer { project.remove() }
        let out = try runMix(
            server,
            [
                "scene": "s",
                "sync": [
                    "times": [0.6, 0.9, 1.2, 1.5, 1.8], "ids": ["left", "right"],
                ],
            ])
        #expect(out.contains("contact 1.500s → unmatched"))
        #expect(out.contains("sync result: 1 unmatched contact"))
        #expect(!out.contains("extra attack"))
        let scene = try project.store.scene("s")
        let report = try SoundSyncMeasure.evaluate(
            SoundSync(times: [0.6, 0.9, 1.2, 1.5, 1.8], ids: ["left", "right"]), scene: scene,
            rendered: SceneMix.render(scene, assets: project.store.assetsURL))
        #expect(report.unmatchedContacts.map(\.time) == [1.5])
        #expect(report.extraAttacks.isEmpty)
        #expect(report.contacts.filter(\.matched).count == 4)
    }

    @Test func honorsOffsetsAndTrimsWithoutBlamingFileStart() async throws {
        try await offPool { try self.offsetsBody() }
    }
    private func offsetsBody() throws {
        var step = AudioRef(src: "lead.wav")
        step.id = "step"
        step.offset = 0.3
        step.trim = 0.2
        var sustained = AudioRef(src: "tone.wav")
        sustained.id = "tone"
        sustained.offset = 0.4
        sustained.trim = 0.1
        sustained.length = 0.35
        let (project, server) = try makeProject(
            label: "sync-offset", duration: 2.5, sounds: [step, sustained],
            files: [
                "lead.wav": hitFile(seconds: 2, hits: [0.5, 1.0]), "tone.wav": steadyTone(seconds: 1),
            ])
        defer { project.remove() }
        let out = try runMix(
            server,
            [
                "scene": "s",
                "sync": [
                    "times": [0.6, 1.1], "ids": ["step"],
                ],
            ])
        #expect(out.contains("sync result: ok"))
        #expect(out.contains("contact 0.600s → attack 0.600s") || out.contains("+0 ms"))
        #expect(out.contains("contact 1.100s → attack 1.100s") || out.contains("+0 ms"))
        #expect(out.contains("isolated clips: step"))
        #expect(out.contains("no extra attacks"))

        let scene = try project.store.scene("s")
        let rendered = SceneMix.render(scene, assets: project.store.assetsURL)
        let tone = try SoundSyncMeasure.evaluate(
            SoundSync(times: [0.42], ids: ["tone"], toleranceMs: 50), scene: scene, rendered: rendered)
        #expect(tone.attacks.isEmpty && tone.unmatchedContacts.count == 1)
        #expect(tone.text.contains("no transient attacks detected"))
    }

    @Test func findsExtraAttacksAndIgnoresOtherClips() async throws {
        try await offPool { try self.extrasBody() }
    }
    private func extrasBody() throws {
        var foot = AudioRef(src: "foot.wav")
        foot.id = "foot"
        foot.offset = 0.5
        var ambient = AudioRef(src: "ambient.wav")
        ambient.id = "ambient"
        ambient.offset = 0.2
        let (project, server) = try makeProject(
            label: "sync-extra", duration: 4, sounds: [foot, ambient],
            files: [
                "foot.wav": hitFile(seconds: 3, hits: [0.1, 0.4, 0.6, 2.4], hz: 700),
                "ambient.wav": hitFile(seconds: 3, hits: [0.7], hz: 1400, amp: 0.9),
            ])
        defer { project.remove() }
        // Foot attacks are 0.6, 0.9, 1.1 and 2.9. Ambient's 0.9 attack must not satisfy contact 1.2.
        let out = try runMix(
            server,
            [
                "scene": "s",
                "sync": [
                    "times": [0.6, 0.9, 1.2], "ids": ["foot"], "toleranceMs": 65,
                ],
            ])
        #expect(out.contains("extra attack 1.100s"))
        #expect(out.contains("contact 1.200s → unmatched"))
        #expect(out.contains("nearest extra attack 1.100s: -100 ms"))
        let syncSection = out.components(separatedBy: "sync:").last ?? ""
        #expect(!syncSection.contains("2.900s"))
        #expect(!syncSection.contains("ambient"))
        #expect(out.contains("sync result: 1 unmatched contact, 1 extra attack"))

        let scene = try project.store.scene("s")
        let rendered = SceneMix.render(scene, assets: project.store.assetsURL)
        let ignored = try SoundSyncMeasure.evaluate(
            SoundSync(times: [0.9, 1.2], ids: ["foot"], toleranceMs: 65), scene: scene, rendered: rendered)
        #expect(ignored.contacts[0].matched && !ignored.contacts[1].matched)
        #expect(ignored.extraAttacks.map { ($0 * 1000).rounded() / 1000 } == [0.6, 1.1])
    }

    @Test func reportsGrossLagAfterLastContact() async throws {
        try await offPool { try self.grossLagBody() }
    }
    private func grossLagBody() throws {
        var note = AudioRef(src: "note.wav")
        note.id = "note"
        note.offset = 2.31
        let (project, server) = try makeProject(
            label: "sync-lag410", duration: 4, sounds: [note],
            files: ["note.wav": hitFile(seconds: 1, hits: [0.1], hz: 1200)])
        defer { project.remove() }
        let out = try runMix(
            server,
            [
                "scene": "s",
                "sync": [
                    "times": [0.6, 1.0, 1.5, 2.0], "ids": ["note"], "toleranceMs": 65,
                ],
            ])
        #expect(out.contains("contact 2.000s → unmatched"))
        #expect(out.contains("nearest extra attack 2.410s: +410 ms"))
        #expect(out.contains("extra attack 2.410s"))
        #expect(out.contains("+410 ms"))
    }

    @Test func rejectsInvalidAndUnsupportedSyncInputs() async throws {
        try await offPool { try self.invalidBody() }
    }
    private func invalidBody() throws {
        var good = AudioRef(src: "hit.wav")
        good.id = "hit"
        good.offset = 0.5
        var muted = AudioRef(src: "hit.wav")
        muted.id = "muted"
        muted.offset = 1
        muted.mute = true
        var excluded = AudioRef(src: "hit.wav")
        excluded.id = "excluded"
        excluded.offset = 1.5
        excluded.minimumIntensity = .full
        var missing = AudioRef(src: "missing.wav")
        missing.id = "missing"
        missing.offset = 0.5
        let (project, server) = try makeProject(
            label: "sync-invalid", duration: 3, sounds: [good, muted, excluded, missing],
            files: ["hit.wav": hitFile(seconds: 1, hits: [0.1])],
            extra: { $0.soundIntensity = .balanced })
        defer { project.remove() }

        func bad(_ sync: JSONValue, extra: [String: JSONValue] = [:]) {
            var args: [String: JSONValue] = ["scene": "s", "sync": sync]
            for (k, v) in extra { args[k] = v }
            #expect(throws: (any Error).self) { try runMix(server, args) }
        }
        bad("hit")
        bad(["ids": ["hit"]])
        bad(["times": [0.5]])
        bad(["times": [], "ids": ["hit"]])
        bad(["times": [0.5, 0.5], "ids": ["hit"]])
        bad(["times": [0.5, 0.4], "ids": ["hit"]])
        bad(["times": [-0.1], "ids": ["hit"]])
        bad(["times": [99], "ids": ["hit"]])
        bad(["times": [0.5], "ids": []])
        bad(["times": [0.5], "ids": ["hit", "hit"]])
        bad(["times": [0.5], "ids": ["nope"]])
        bad(["times": [0.5], "ids": ["muted"]])
        bad(["times": [0.5], "ids": ["excluded"]])
        bad(["times": [0.5], "ids": ["missing"]])
        bad(["times": [0.5], "ids": ["hit"], "toleranceMs": 0])
        bad(["times": [0.5], "ids": ["hit"], "toleranceMs": 999])
        bad(["times": [0.5], "ids": ["hit"], "extra": true])
        bad(["times": [0.5], "ids": ["hit"], "toleranceMs": "fast"])
        let tooMany = (0..<129).map { JSONValue.number(Double($0) * 0.01) }
        bad(["times": .array(tooMany), "ids": ["hit"]])
        let tooManyIDs = (0..<33).map { JSONValue.string("id\($0)") }
        bad(["times": [0.5], "ids": .array(tooManyIDs)])
        bad(["times": [0.5], "ids": ["hit"]], extra: ["joined": true])
        bad(["times": [0.5], "ids": ["hit"]], extra: ["scenes": ["*"]])
        bad(["times": [0.5], "ids": ["hit"]], extra: ["omit": ["hit"]])
        #expect(throws: (any Error).self) {
            try runMix(server, ["scene": "s", "sync": ["times": [0.5], "ids": ["hit"]], "joined": true])
        }

        let ok = try runMix(server, ["scene": "s", "sync": ["times": [0.6], "ids": ["hit"]]])
        #expect(ok.contains("sync result: ok") && ok.contains("LUFS integrated"))
        let plain = try runMix(server, ["scene": "s"])
        #expect(!plain.contains("sync:"))
    }

    @Test func toolAdvertisesSyncAndRejectsLongWindow() async throws {
        try await offPool { try self.schemaBody() }
    }
    private func schemaBody() throws {
        var ref = AudioRef(src: "hit.wav")
        ref.id = "hit"
        ref.offset = 0.5
        let (project, server) = try makeProject(
            label: "sync-schema", duration: 200, sounds: [ref], files: ["hit.wav": hitFile(seconds: 1, hits: [0.1])])
        defer { project.remove() }
        let tool = try #require(server.tools.first { $0.name == "mix_check" })
        #expect(tool.schema["properties"]?["sync"] != nil)
        #expect(tool.description.contains("sync") && tool.description.contains("signed"))
        #expect(throws: (any Error).self) {
            try runMix(server, ["scene": "s", "sync": ["times": [1, 130], "ids": ["hit"], "toleranceMs": 65]])
        }
    }
}
