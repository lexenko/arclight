import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct GestureMorphTests {
    private func source(contact: Double = 0.08, seconds: Double = 0.5, seed: UInt64 = 7) -> Stereo {
        let rate = Stereo.rate
        let count = Int(seconds * rate)
        var l = [Float](repeating: 0, count: count)
        var r = [Float](repeating: 0, count: count)
        var rng = SoundSynth.SplitMix(seed: seed)
        for i in 0..<count {
            let v = Float(rng.noise() * 0.015)
            l[i] = v
            r[i] = v
        }
        let start = Int((contact * rate).rounded())
        let attack = Int(0.024 * rate)
        for j in 0..<attack where start + j < count {
            let env = Float(exp(-Double(j) / (0.006 * rate)))
            let tone = Float(sin(2 * .pi * 1800 * Double(j) / rate))
            let v = (j == 0 ? 0.9 : 0) + 0.55 * env * tone
            l[start + j] += v
            r[start + j] += v * 0.9
        }
        let rub = Int(0.3 * rate)
        for j in 0..<rub where start + attack + j < count {
            let env = Float(0.12 + 0.18 * exp(-Double(j) / (0.12 * rate)))
            l[start + attack + j] += Float(rng.noise()) * env
            r[start + attack + j] += Float(rng.noise()) * env
        }
        return Stereo(l: l, r: r)
    }

    private func energy(_ x: [Float], _ range: Range<Int>) -> Double {
        let safe = range.clamped(to: 0..<x.count)
        var sum = 0.0
        for i in safe {
            let v = Double(x[i])
            sum += v * v
        }
        return sum
    }

    /// Fraction of total energy within ±halfBandHz DFT bins of the exact target chord frequencies.
    private func tonalFraction(_ audio: Stereo, midi: [Double], halfBand: Double = 12) -> Double {
        let raw = audio.mono
        let factor = 8
        let n = raw.count / factor
        var x = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for j in 0..<factor { sum += Double(raw[i * factor + j]) }
            x[i] = sum / Double(factor)
        }
        let sampleRate = Stereo.rate / Double(factor)
        let binHz = sampleRate / Double(n)
        var sumSquares = 0.0
        for v in x { sumSquares += v * v }
        guard sumSquares > 0 else { return 0 }
        var tonal = 0.0
        for note in Set(midi) {
            let hz = 440 * pow(2, (note - 69) / 12)
            let lo = max(1, Int(((hz - halfBand) / binHz).rounded(.up)))
            let hi = max(lo, Int(((hz + halfBand) / binHz).rounded(.down)))
            for k in lo...hi {
                let w = 2 * Double.pi * Double(k) / Double(n)
                let cw = cos(w)
                let sw = sin(w)
                var wr = 1.0
                var wi = 0.0
                var re = 0.0
                var im = 0.0
                for v in x {
                    re += v * wr
                    im += v * wi
                    let next = wr * cw - wi * sw
                    wi = wr * sw + wi * cw
                    wr = next
                }
                tonal += re * re + im * im
            }
        }
        return tonal / (Double(n) * sumSquares)
    }

    @Test func transientTimingStaysWithinOneSampleAcrossInterpolation() throws {
        let input = source()
        let contacts = [0.2, 0.5, 0.8]
        let beats = [0.25, 0.55, 0.85]
        let midi = [57.0, 60, 64]
        let rate = Stereo.rate
        for lambda in [0.0, 0.5, 1.0] {
            let spec = GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: lambda, midi: midi, keepTransientMs: 24, duration: 1.4)
            let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
            let transientLength = Int(0.024 * rate)
            let expected = contacts.indices.map {
                Int((((1 - lambda) * contacts[$0] + lambda * beats[$0]) * rate).rounded())
            }
            #expect(out.timing.samples == expected)
            for (k, sample) in expected.enumerated() {
                // First nonzero sample of the dry transient is the contact itself.
                let onset = out.transient.l.firstIndex(where: { abs($0) > 0.01 })
                if k == 0 {
                    let found = try #require(onset)
                    #expect(abs(found - sample) <= 1, "lambda \(lambda): onset \(found) vs \(sample)")
                }
                let local = (sample - 8)..<(sample + 2)
                #expect(energy(out.transient.l, local) > 0.1, "transient exists at beat \(k + 1)")
                let tail = (sample + 14)..<(sample + transientLength - 1)
                #expect(energy(out.transient.l, tail) > 0.001, "dry attack kept for keepTransientMs")
                let after = (sample + transientLength + 2)..<(sample + transientLength + 200)
                #expect(energy(out.transient.l, after) == 0, "transient lane stops at keepTransientMs")
                if k + 1 < expected.count {
                    let gap = (sample + transientLength + 2)..<(expected[k + 1] - 2)
                    #expect(energy(out.transient.l, gap) == 0, "no transient fill between contacts")
                }
            }
            // Dry transient preserves the source attack shape (left and right channels separately).
            let first = expected[0]
            let attack = Int(0.024 * rate)
            var dotL = 0.0, dotR = 0.0, srcL = 0.0, srcR = 0.0, outL = 0.0, outR = 0.0
            let contactSample = Int((0.08 * rate).rounded())
            for j in 0..<(attack - 20) {
                let a = Double(input.l[contactSample + j]), b = Double(out.transient.l[first + j])
                dotL += a * b
                srcL += a * a
                outL += b * b
                let c = Double(input.r[contactSample + j]), d = Double(out.transient.r[first + j])
                dotR += c * d
                srcR += c * c
                outR += d * d
            }
            #expect(dotL / (srcL * outL).squareRoot() > 0.999)
            #expect(dotR / (srcR * outR).squareRoot() > 0.999)
        }
    }

    @Test func lockedContactsStayFreeAndCrossedCurvesAreRejected() throws {
        let spec = GestureMorph.Spec(
            contacts: [0.2, 0.5, 0.8], beats: [0.3, 0.6, 0.9], lambda: 1, lock: [1], midi: [60], duration: 1.2)
        let timing = try GestureMorph.timing(spec)
        #expect(timing.times == [0.3, 0.5, 0.9])
        let crossing = GestureMorph.Spec(
            contacts: [0.2, 0.5], beats: [0.6, 0.7], lambda: 1, lock: [1], midi: [60], duration: 1.2)
        #expect(throws: (any Error).self) { try GestureMorph.timing(crossing) }
    }

    @Test func omittedBeatLeavesACleanGap() throws {
        let input = source()
        let contacts = [0.15, 0.4, 0.65, 0.9, 1.15, 1.4]
        let beats = [0.2, 0.45, 0.7, 0.95, 1.2, 1.45]
        let spec = GestureMorph.Spec(
            contacts: contacts, beats: beats, lambda: 0.5, omitBeat: 3, midi: [57, 60, 64, 67], duration: 1.9)
        let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
        let rate = Stereo.rate
        let omitted = try #require(out.timing.omittedTime)
        #expect(abs(omitted - 0.675) < 1e-9)
        #expect(out.timing.active == [0, 1, 3, 4, 5])
        #expect(out.timing.times.count == 5)
        let omittedSample = Int((omitted * rate).rounded())
        let nextSample = Int((0.925 * rate).rounded())
        let previousSample = Int((0.425 * rate).rounded())
        // No dry transient around the missing beat.
        #expect(energy(out.transient.l, (omittedSample - 12)..<(omittedSample + 1200)) == 0)
        // No rub onset between the omitted beat and the next one.
        #expect(energy(out.rub.l, (omittedSample - 4)..<(nextSample - 2)) == 0)
        // Neighbouring beats still sound, and harmony rings from the previous beat.
        #expect(energy(out.transient.l, (previousSample - 8)..<(previousSample + 2)) > 0.1)
        #expect(energy(out.transient.l, (nextSample - 8)..<(nextSample + 2)) > 0.1)
        #expect(energy(out.rub.l, (nextSample + 20)..<(nextSample + 600)) > 0.001)
        #expect(energy(out.harmony.l, omittedSample..<(omittedSample + 2000)) > 0.0001)
        // Omitting the first beat shifts the active list and leaves the opening clean.
        let first = GestureMorph.Spec(
            contacts: contacts, beats: beats, lambda: 0, omitBeat: 1, midi: [60], duration: 1.9)
        let firstOut = try GestureMorph.render(source: input, contact: 0.08, spec: first)
        #expect(firstOut.timing.active.first == 1)
        #expect(energy(firstOut.transient.l, 0..<Int((0.15 * rate).rounded() - 4)) == 0)
    }

    @Test func lambdaMorphsDiffuseNoiseIntoResonantChordTones() throws {
        let input = source()
        let contacts = [0.15, 0.35, 0.55, 0.75, 0.95, 1.15, 1.35, 1.55]
        let beats = [0.2, 0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.6]
        let midi = [57.0, 60, 64, 67]
        var fractions: [Double] = []
        for lambda in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let spec = GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: lambda, midi: midi, t60: 0.9, duration: 2.0)
            let out = try GestureMorph.render(source: input, contact: 0.08, spec: spec)
            #expect(out.harmony.count == out.rub.count && out.rub.count == out.transient.count)
            #expect(out.harmony.l.allSatisfy(\.isFinite) && out.harmony.r.allSatisfy(\.isFinite))
            #expect(out.harmony.peak > 0.05 && out.harmony.peak <= Float(pow(10, -5.9 / 20)))
            fractions.append(tonalFraction(out.harmony, midi: midi))
        }
        #expect(fractions[0] < 0.05, "free/diffuse end is broadband noise: \(fractions[0])")
        #expect(fractions[4] > 0.25, "beat-locked/ringing end is focused on the chord: \(fractions[4])")
        #expect(fractions[2] > fractions[0] + 0.05 && fractions[2] < fractions[4] - 0.05)
        for i in 1..<fractions.count {
            #expect(fractions[i] > fractions[i - 1] - 0.01, "smooth increase \(fractions)")
            #expect(fractions[i] - fractions[i - 1] < 0.25, "no jump \(fractions)")
        }
        // At λ=0 harmony equals the diffuse rub excitation; at λ=1 it abandons it.
        let free = try GestureMorph.render(
            source: input, contact: 0.08,
            spec: GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: 0, midi: midi, t60: 0.9, duration: 2.0))
        #expect(tonalFraction(free.rub, midi: midi) < 0.05)
        // Each chord tone is present in the ringing end.
        let ring = try GestureMorph.render(
            source: input, contact: 0.08,
            spec: GestureMorph.Spec(
                contacts: contacts, beats: beats, lambda: 1, midi: midi, t60: 0.9, duration: 2.0))
        for note in midi {
            let single = tonalFraction(ring.harmony, midi: [note])
            #expect(single > 0.02, "mode \(note) present: \(single)")
        }
    }

    @Test func determinismSeedsAndMalformedSpecs() throws {
        let input = source()
        let base = GestureMorph.Spec(
            contacts: [0.2, 0.5], beats: [0.25, 0.55], lambda: 0.6, midi: [60, 64], duration: 1.0, seed: 3)
        let a = try GestureMorph.render(source: input, contact: 0.08, spec: base)
        let b = try GestureMorph.render(source: input, contact: 0.08, spec: base)
        #expect(a == b)
        var other = base
        other.seed = 4
        let c = try GestureMorph.render(source: input, contact: 0.08, spec: other)
        #expect(c.rub != a.rub)
        let bad: [GestureMorph.Spec] = [
            GestureMorph.Spec(contacts: [0.2, 0.5], beats: [0.3], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.5, 0.2], beats: [0.6, 0.7], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2, 0.5], beats: [0.3, 0.3], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lambda: 1.5, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lambda: .nan, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], omitBeat: 2, midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [140], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], lock: [2], midi: [60], duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], keepTransientMs: 0, duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], t60: 20, duration: 1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], duration: 0.1),
            GestureMorph.Spec(contacts: [0.2], beats: [0.3], omitBeat: 1, midi: [60], duration: 1),
        ]
        for spec in bad {
            #expect(throws: (any Error).self) { try GestureMorph.render(source: input, contact: 0.08, spec: spec) }
        }
        #expect(throws: (any Error).self) {
            try GestureMorph.render(
                source: input, contact: 2.0,
                spec: GestureMorph.Spec(contacts: [0.2], beats: [0.3], midi: [60], duration: 1))
        }
        #expect(throws: (any Error).self) {
            try GestureMorph.render(
                source: Stereo(count: 4800), contact: 0.02,
                spec: GestureMorph.Spec(contacts: [0.02], beats: [0.03], midi: [60], duration: 0.5))
        }
    }

    // MARK: - sound_morph tool

    @Test func soundMorphPrintsThreePartsWithSharedMotifID() throws {
        let scene = Scene(id: "study", duration: 6)
        let project = try TempProject("morph", scenes: [scene])
        defer { project.remove() }
        let take = source()
        try SceneMix.write(take, to: project.store.assetsURL.appendingPathComponent("stroke.wav"))
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let tool = try #require(server.tools.first { $0.name == "sound_morph" })
        let args: [String: JSONValue] = [
            "scene": "study", "id": "chalk", "src": "stroke.wav", "contact": 0.08, "at": 0.5,
            "contacts": [0.1, 0.35, 0.6], "beats": [0.15, 0.4, 0.65], "lambda": 0.75, "omitBeat": 2,
            "midi": [57, 60, 64], "t60": 0.7, "duration": 1.5, "role": "music",
        ]
        let result = try tool.run(args)
        let summary = result.compactMap { $0["text"]?.string }.joined(separator: "\n")
        #expect(summary.contains("motif chalk") && summary.contains("omitted beat 2"))
        let saved = try ProjectStore(url: project.url).scene("study")
        let ids = ["chalk-transient", "chalk-rub", "chalk-harmony"]
        for (i, id) in ids.enumerated() {
            let clip = try #require(saved.sound(id))
            #expect(clip.offset == 0.5 && clip.role == "music")
            #expect(clip.src.hasPrefix("chalk-"))
            #expect(
                FileManager.default.fileExists(atPath: project.store.assetsURL.appendingPathComponent(clip.src).path))
            let audio = try Stereo.read(project.store.assetsURL.appendingPathComponent(clip.src))
            #expect(abs(audio.duration - 1.5) < 0.01)
            #expect(audio.peak > 0.1)
            #expect(summary.contains("\(id) = \(clip.src)"))
            if i == 0 { #expect(clip.src.contains("chalk-transient")) }
        }
        // A fresh call with the same motif needs replace:true; unrelated sounds survive.
        #expect(throws: (any Error).self) { try tool.run(args) }
        var replaced = args
        replaced["replace"] = true
        replaced["lambda"] = 1
        _ = try tool.run(replaced)
        let after = try ProjectStore(url: project.url).scene("study")
        #expect(after.sounds?.count == 3)
        #expect(after.sound("chalk-rub")?.src != saved.sound("chalk-rub")?.src)
        #expect(throws: (any Error).self) {
            try tool.run([
                "scene": "study", "id": "bad id!", "src": "stroke.wav", "contacts": [0.1], "beats": [0.2], "midi": [60],
            ])
        }
        #expect(throws: (any Error).self) {
            try tool.run(["id": "fresh", "contacts": [0.1], "beats": [0.2], "midi": [60], "src": "missing.wav"])
        }
        // Local Foley catalog takes work without a project asset.
        let local = try tool.run([
            "id": "pencil", "take": "foley-pencil", "contacts": [0.1, 0.3], "beats": [0.2, 0.4], "midi": [60],
            "duration": 0.8, "place": false,
        ])
        let localText = local.compactMap { $0["text"]?.string }.joined()
        #expect(localText.contains("not placed"))
    }

    // MARK: - SoundBridge core

    @Test func cutPositionsFollowJoinedAndLegacyMath() throws {
        let scenes = [Scene(id: "a", duration: 1.1), Scene(id: "b", duration: 0.7), Scene(id: "c", duration: 1)]
        for fps in [30.0, 24.0, 23.976] {
            let cutB = try SoundBridge.cut(scenes: scenes, fps: fps, before: "b")
            let frames = Int((1.1 * fps).rounded(.up))
            #expect(cutB.prefixFrames == frames)
            #expect(cutB.sample == Int((Double(frames) / fps * Stereo.rate).rounded()))
            let cutC = try SoundBridge.cut(scenes: scenes, fps: fps, before: "c")
            let framesC = frames + Int((0.7 * fps).rounded(.up))
            #expect(cutC.sample == Int((Double(framesC) / fps * Stereo.rate).rounded()))
            let legacy = try SoundBridge.cut(scenes: scenes, fps: fps, before: "c", legacy: true)
            let legacyExpected =
                Int((Double(frames) / fps * Stereo.rate).rounded())
                + Int((Double(Int((0.7 * fps).rounded(.up))) / fps * Stereo.rate).rounded())
            #expect(legacy.sample == legacyExpected)
        }
        #expect(throws: (any Error).self) { try SoundBridge.cut(scenes: scenes, fps: 30, before: "a") }
        #expect(throws: (any Error).self) { try SoundBridge.cut(scenes: scenes, fps: 30, before: "missing") }
    }

    @Test func incomingContactAlignmentRejectsUnavailableHandles() throws {
        var clip = AudioRef(src: "x.wav")
        clip.id = "air"
        let cut = 48000
        // Aligned contact lands on cut − lead.
        let aligned = try SoundBridge.incoming(clip, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        #expect(abs(aligned.placement.contact! - 0.68) < 1e-9)
        #expect(abs(aligned.placement.preRoll! - 0.25) < 1e-9)
        #expect(abs(aligned.placement.lead! - 0.32) < 1e-9)
        #expect(
            aligned.placement.offsetSample == Int((0.68 * Stereo.rate).rounded()) - Int((0.25 * Stereo.rate).rounded()))
        // Start alignment ignores any contact.
        let started = try SoundBridge.incoming(clip, leadMs: 320, contact: nil, fileDuration: 1.0, cutSample: cut)
        #expect(started.placement.offsetSample == cut - Int((0.32 * Stereo.rate).rounded()))
        #expect(started.placement.contact == nil && abs(started.placement.lead! - 0.32) < 1e-9)
        // Reverse, trim past contact, contact outside take and negative timeline offsets.
        var reverse = clip
        reverse.reverse = true
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(reverse, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        }
        var trimmed = clip
        trimmed.trim = 0.3
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(trimmed, leadMs: 320, contact: 0.25, fileDuration: 1.0, cutSample: cut)
        }
        #expect(throws: (any Error).self) {
            try SoundBridge.incoming(clip, leadMs: 320, contact: 1.5, fileDuration: 1.0, cutSample: cut)
        }
        let early = try SoundBridge.incoming(clip, leadMs: 1200, contact: nil, fileDuration: 1.0, cutSample: 24000)
        #expect(early.placement.offsetSample == -33600)
        #expect(abs(early.placement.skipped - 0.7) < 1e-9)
        #expect(abs(early.placement.lead! - 0.5) < 1e-9)
    }

    @Test func outgoingCarryReportsTailTruncationAndShortfall() throws {
        var clip = AudioRef(src: "ring.wav")
        clip.id = "ring"
        clip.offset = 0.5
        let cut = 48000
        let normal = try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 2.0, cutSample: cut)
        #expect(normal.clip.length == 0.96)
        #expect(abs(normal.placement.end - 1.46) < 1e-9)
        #expect(abs(normal.placement.tail! - 0.46) < 1e-9)
        #expect(abs(normal.placement.truncation! - 1.04) < 1e-9)
        #expect(normal.placement.shortfall! < 1e-9)
        #expect(normal.placement.endSample == cut + Int((0.46 * Stereo.rate).rounded()))
        let short = try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 0.5, cutSample: cut)
        #expect(abs(short.placement.shortfall! - 0.46) < 1e-9)
        #expect(abs(short.placement.end - 1.0) < 1e-9)
        #expect(abs(short.placement.tail! - 0.0) < 1e-9)
        clip.offset = 1.5
        #expect(throws: (any Error).self) {
            try SoundBridge.outgoing(clip, carryMs: 460, fileDuration: 2.0, cutSample: cut)
        }
    }

    // MARK: - sound_bridge joined alignment and safe upsert

    private func writeImpulseAsset(_ store: ProjectStore, name: String, contact: Double) throws {
        let rate = Stereo.rate
        var s = Stereo(count: Int(rate))
        let at = Int((contact * rate).rounded())
        s.l[at] = 0.5
        s.r[at] = 0.5
        try SceneMix.write(s, to: store.assetsURL.appendingPathComponent(name))
    }

    private func writeSineAsset(_ store: ProjectStore, name: String, seconds: Double, hz: Double = 300) throws {
        let rate = Stereo.rate
        let count = Int(seconds * rate)
        var s = Stereo(count: count)
        for i in 0..<count {
            let v = Float(sin(2 * .pi * hz * Double(i) / rate) * 0.2)
            s.l[i] = v
            s.r[i] = v
        }
        try SceneMix.write(s, to: store.assetsURL.appendingPathComponent(name))
    }

    private func bridgeServer(_ project: TempProject, fps: Double) throws -> MCPServer {
        var p = project.store.project
        p.fps = fps
        try project.store.update(project: p)
        return MCPServer(projectPath: project.url.path, chat: true)
    }

    @Test(arguments: [30.0, 24.0, 23.976])
    func jCutContactLandsWithinOneSampleOnJoinedMix(fps: Double) throws {
        let project = try TempProject(
            "bridge-j", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 1.5)])
        defer { project.remove() }
        let server = try bridgeServer(project, fps: fps)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        let result = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 320, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        let jSummary = result.compactMap { $0["text"]?.string }.joined()
        #expect(jSummary.contains("soundtrack: 1 clips (1 added"))
        let store = try ProjectStore(url: project.url)
        let track = try #require(store.project.soundtrack?.first { $0.id == "air" })
        #expect(track.role == "sfx")
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * fps).rounded(.up))) }
        let cut = Int((Double(counts[0]) / fps * Stereo.rate).rounded())
        let expectedContact = cut - Int((0.32 * Stereo.rate).rounded())
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: fps, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.05 }
        #expect(hits.count == 1)
        let found = try #require(hits.first)
        #expect(abs(found - expectedContact) <= 1, "fps \(fps): impulse \(found) vs \(expectedContact)")
        #expect(abs(mix.l[found]) > 0.3 && abs(mix.r[found]) > 0.3)
        // Start alignment places the file start at cut − lead, so the impulse is 0.25s later.
        let startArgs: [String: JSONValue] = [
            "cut": "s2.in",
            "incoming": ["id": "air", "src": "air.wav", "leadMs": 320, "align": "start", "role": "sfx"],
        ]
        _ = try tool.run(startArgs)
        let startedStore = try ProjectStore(url: project.url)
        #expect(startedStore.project.soundtrack?.count == 1)
        let startedMix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: fps, project: startedStore.project, assets: startedStore.assetsURL)
        )
        let startedHits = (0..<startedMix.count).filter { abs(startedMix.l[$0]) > 0.05 }
        let startedFound = try #require(startedHits.first)
        let expectedStart = cut - Int((0.32 * Stereo.rate).rounded()) + Int((0.25 * Stereo.rate).rounded())
        #expect(abs(startedFound - expectedStart) <= 1)
    }

    @Test func lCutCarriesPastCutWithoutGlobalTail() throws {
        let project = try TempProject(
            "bridge-l", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 0.7)])
        defer { project.remove() }
        let server = try bridgeServer(project, fps: 30)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        try writeSineAsset(project.store, name: "ring.wav", seconds: 2.0)
        let result = try tool.run([
            "cut": "s2.in",
            "outgoing": ["id": "ring", "src": "ring.wav", "at": 0.5, "carryMs": 460, "role": "sfx"],
        ])
        let summary = result.compactMap { $0["text"]?.string }.joined(separator: "\n")
        #expect(summary.contains("tail 0.46") && summary.contains("truncation"))
        let store = try ProjectStore(url: project.url)
        #expect(store.project.soundTail == nil, "single L-cut must not enable a global tail")
        let track = try #require(store.project.soundtrack?.first { $0.id == "ring" })
        let cut = Int((Double(30) / 30 * Stereo.rate).rounded())
        let endSample = cut + Int((0.46 * Stereo.rate).rounded())
        #expect(abs(track.offset! - 0.5) < 1e-9)
        #expect(abs((track.offset ?? 0) + (track.length ?? 0) - Double(endSample) / Stereo.rate) < 1e-9)
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * 30).rounded(.up))) }
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: 30, project: store.project, assets: store.assetsURL))
        #expect(mix.count == Int((Double(counts.reduce(0, +)) / 30 * Stereo.rate).rounded()), "no tail extension")
        // Sound carries across the cut, ends exactly at the L-cut end, and stays silent after.
        #expect(abs(mix.l[cut - 100]) > 0.02 && abs(mix.l[cut + 100]) > 0.02)
        let last = (0..<min(endSample + 100, mix.count)).last { abs(mix.l[$0]) > 0.005 }
        let foundLast = try #require(last)
        #expect(abs(foundLast - (endSample - 1)) <= 1, "last sample \(foundLast) vs \(endSample - 1)")
        #expect(mix.l[endSample..<min(endSample + 200, mix.count)].allSatisfy { abs($0) < 0.0005 })
    }

    @Test func bridgeUpsertsByIDPreservingUnrelatedTracksAndReResolvesAfterEdits() throws {
        let project = try TempProject(
            "bridge-upsert", scenes: [Scene(id: "s1", duration: 1.0), Scene(id: "s2", duration: 1.5)])
        defer { project.remove() }
        var p = project.store.project
        var bed = AudioRef(src: "bed.wav")
        bed.id = "bed"
        bed.role = "music"
        bed.offset = 0
        bed.gain = 0.5
        var unnamed = AudioRef(src: "legacy.wav")
        unnamed.role = "ambience"
        p.soundtrack = [bed, unnamed]
        try project.store.update(project: p)
        let silent = Stereo(count: 48000)
        try SceneMix.write(silent, to: project.store.assetsURL.appendingPathComponent("bed.wav"))
        try SceneMix.write(silent, to: project.store.assetsURL.appendingPathComponent("legacy.wav"))
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        try writeSineAsset(project.store, name: "ring.wav", seconds: 2.0)
        let server = try bridgeServer(project, fps: 24)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 320, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        var store = try ProjectStore(url: project.url)
        let ids = store.project.soundtrack?.compactMap(\.id)
        #expect(ids == ["bed", "air"])
        #expect(store.project.soundtrack?.first == bed, "unrelated bed untouched")
        #expect(store.project.soundtrack?.count == 3)
        #expect(
            store.project.soundtrack?.contains { $0.id == nil && $0.src == "legacy.wav" } == true,
            "unnamed track preserved")
        // Preview reports without saving.
        let beforePreview = store.project
        let previewText = try tool.run([
            "cut": "s2.in", "preview": true,
            "incoming": ["id": "preview", "src": "air.wav", "leadMs": 100, "role": "sfx"],
        ]).compactMap { $0["text"]?.string }.joined()
        #expect(previewText.contains("preview only"))
        #expect(try ProjectStore(url: project.url).project == beforePreview)
        // Add outgoing, then update incoming in place by ID.
        _ = try tool.run([
            "cut": "s2.in",
            "outgoing": ["id": "ring", "src": "ring.wav", "at": 0.6, "carryMs": 400, "role": "sfx"],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let firstAir = try #require(store.project.soundtrack?.first { $0.id == "air" })
        let firstRing = try #require(store.project.soundtrack?.first { $0.id == "ring" })
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 120, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let secondAir = try #require(store.project.soundtrack?.first { $0.id == "air" })
        #expect(secondAir.offset! > firstAir.offset!)
        #expect(store.project.soundtrack?.first == bed)
        #expect(store.project.soundtrack?.first { $0.id == "ring" } == firstRing)
        // Changing an earlier scene length moves the cut; re-running re-resolves alignment.
        let scenesBefore = store.orderedScenes
        let countsBefore = scenesBefore.map { max(1, Int(($0.duration * 24).rounded(.up))) }
        let cutBefore = Int((Double(countsBefore[0]) / 24 * Stereo.rate).rounded())
        var s1 = try store.scene("s1")
        s1.duration = 1.5
        _ = try store.save(scene: s1, summary: "longer scene")
        _ = try tool.run([
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 120, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ])
        store = try ProjectStore(url: project.url)
        #expect(store.project.soundtrack?.count == 4)
        #expect(store.project.soundtrack?.compactMap(\.id) == ["bed", "air", "ring"])
        let scenesAfter = store.orderedScenes
        let countsAfter = scenesAfter.map { max(1, Int(($0.duration * 24).rounded(.up))) }
        let cutAfter = Int((Double(countsAfter[0]) / 24 * Stereo.rate).rounded())
        #expect(cutAfter > cutBefore)
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenesAfter, counts: countsAfter, fps: 24, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.3 }
        let resolved = hits.filter { abs($0 - (cutAfter - Int((0.12 * Stereo.rate).rounded()))) <= 2 }
        #expect(resolved.count == 1 && hits.count == 1, "incoming re-resolved to new cut")
    }

    @Test func bridgeRejectsDoublePlaybackUnlessPromoted() throws {
        var s1 = Scene(id: "s1", duration: 1.0)
        var air = AudioRef(src: "air.wav")
        air.id = "air"
        air.offset = 0.1
        air.role = "sfx"
        s1.sounds = [air]
        let project = try TempProject("bridge-promote", scenes: [s1, Scene(id: "s2", duration: 1.0)])
        defer { project.remove() }
        try writeImpulseAsset(project.store, name: "air.wav", contact: 0.25)
        let server = try bridgeServer(project, fps: 30)
        let tool = try #require(server.tools.first { $0.name == "sound_bridge" })
        let args: [String: JSONValue] = [
            "cut": "s2.in",
            "incoming": [
                "id": "air", "src": "air.wav", "leadMs": 200, "align": "contact", "contact": 0.25, "role": "sfx",
            ],
        ]
        #expect(throws: ToolError.self) { try tool.run(args) }
        var promoted = args
        promoted["promote"] = true
        let text = try tool.run(promoted).compactMap { $0["text"]?.string }.joined()
        #expect(text.contains("promoted air from s1"))
        let store = try ProjectStore(url: project.url)
        #expect(try store.scene("s1").sound("air") == nil, "promoted clip removed from the scene")
        #expect(store.project.soundtrack?.contains { $0.id == "air" } == true)
        // No duplicated impulse: only the soundtrack clip plays it.
        let scenes = store.orderedScenes
        let counts = scenes.map { max(1, Int(($0.duration * 30).rounded(.up))) }
        let mix = try #require(
            ProjectSound.joined(
                scenes: scenes, counts: counts, fps: 30, project: store.project, assets: store.assetsURL))
        let hits = (0..<mix.count).filter { abs(mix.l[$0]) > 0.05 }
        #expect(hits.count == 1)
    }
}
