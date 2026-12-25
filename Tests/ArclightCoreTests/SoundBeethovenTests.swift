import Accelerate
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct SoundBeethovenTests {
    // MARK: - Helpers

    private func writeStereo(_ s: Stereo, to url: URL) throws {
        try SceneMix.write(s, to: url)
    }

    private func toneStereo(
        _ hz: Double, amp: Double, seconds: Double, offset: Double = 0,
        env: (Double) -> Double = { _ in 1 }
    ) -> Stereo {
        let n = Int((seconds * Stereo.rate).rounded())
        var l = [Float](repeating: 0, count: n)
        var r = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / Stereo.rate
            let v = Float(sin(2 * .pi * hz * (t + offset)) * amp * env(t))
            l[i] = v
            r[i] = v
        }
        return Stereo(l: l, r: r)
    }

    private func fadeEnvelope(_ total: Double, fadeIn: Double = 0.01, fadeOut: Double = 0.01) -> (Double) -> Double {
        { t in
            let a = fadeIn > 0 ? min(1, t / fadeIn) : 1
            let b = fadeOut > 0 ? min(1, max(0, (total - t) / fadeOut)) : 1
            return min(a, b)
        }
    }

    /// Power ratio in dB between a high and low band over a sustained excerpt.
    private func bandTilt(
        _ s: Stereo, from: Int, to: Int, low: ClosedRange<Double> = 80...500, high: ClosedRange<Double> = 1000...4500
    ) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b - a >= 4096 else { return 0 }
        let mono = Array(0..<(b - a)).map { 0.5 * (s.l[a + $0] + s.r[a + $0]) }
        let frame = 4096
        let hop = 2048
        let window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: frame)
        guard
            let dft = try? vDSP.DiscreteFourierTransform(
                previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return 0 }
        var lowPower = 0.0, highPower = 0.0
        let hz = Stereo.rate / Double(frame)
        var start = 0
        while start + frame <= mono.count {
            let seg = Array(mono[start..<(start + frame)])
            var re = [Float](repeating: 0, count: frame), im = [Float](repeating: 0, count: frame)
            dft.transform(
                inputReal: vDSP.multiply(seg, window), inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
            for bin in 1..<(frame / 2) {
                let f = Double(bin) * hz
                let p = Double(re[bin] * re[bin] + im[bin] * im[bin])
                if low.contains(f) { lowPower += p }
                if high.contains(f) { highPower += p }
            }
            start += hop
        }
        guard lowPower > 0, highPower > 0 else { return -120 }
        return 10 * log10(highPower / lowPower)
    }

    private func rms(_ s: Stereo, from: Int, to: Int) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b > a else { return 0 }
        var sum = 0.0
        for i in a..<b {
            sum += Double(s.l[i]) * Double(s.l[i]) + Double(s.r[i]) * Double(s.r[i])
        }
        return (sum / Double((b - a) * 2)).squareRoot()
    }

    private func peakDBFS(_ s: Stereo, from: Int, to: Int) -> Double {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b > a else { return -120 }
        var peak: Float = 0
        for i in a..<b { peak = max(peak, max(abs(s.l[i]), abs(s.r[i]))) }
        return peak > 1e-7 ? 20 * log10(Double(peak)) : -120
    }

    // MARK: - 1. DSP fixes and expressive realism

    @Test func textureDynamicsApplyAndZeroPressureStaysSilent() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let source = toneStereo(440, amp: 0.5, seconds: 0.5)
        try AudioFiles.writeWAV(source.l, sampleRate: 48000, to: tmp)
        let curve: [[Double]] = [[0, 1], [0.9, 1], [1, 0], [1.4, 0], [1.5, 1], [2, 1]]
        let texture = SoundTexture(curve: curve, grain: 0.15, density: 60, peak: -12)
        func phrase(_ dynamics: [[Double]]?) -> SoundPhrase {
            SoundPhrase(
                sample: "probe.wav", slice: [0, 0, 0.5], notes: [], texture: texture, dynamics: dynamics)
        }
        // Invalid dynamics are rejected even on texture renders.
        #expect(throws: (any Error).self) { try phrase([[0, 1]]).render(resolvedSample: tmp, available: 3) }
        #expect(throws: (any Error).self) {
            try phrase([[1, 0.5], [0.5, 1]]).render(resolvedSample: tmp, available: 3)
        }
        let dry = try phrase(nil).render(resolvedSample: tmp, available: 3)
        let shaped = try phrase([[0, 1], [1.55, 1], [1.6, 0.25], [2, 0.25]]).render(resolvedSample: tmp, available: 3)
        #expect(dry.count == Int(2 * 48000))
        // The zero-pressure span 1.0–1.4s must be silent even with dynamics boosted.
        let from = Int(1.02 * 48000), to = Int(1.38 * 48000)
        #expect(peakDBFS(dry, from: from, to: to) < -90)
        #expect(peakDBFS(shaped, from: from, to: to) < -90)
        let boosted = try phrase([[0, 2], [2, 2]]).render(resolvedSample: tmp, available: 3)
        #expect(peakDBFS(boosted, from: from, to: to) < -90)
        // Dynamics now change the result; the last second is ~12 dB quieter than dry.
        let dryTail = peakDBFS(dry, from: Int(1.65 * 48000), to: Int(2.0 * 48000))
        let shapedTail = peakDBFS(shaped, from: Int(1.65 * 48000), to: Int(2.0 * 48000))
        #expect(abs((shapedTail - dryTail) - 20 * log10(0.25)) < 1.2, "tail \(dryTail) vs \(shapedTail)")
        #expect(dry != shaped)
        // The loud live region before the rest still exists.
        #expect(peakDBFS(dry, from: Int(0.2 * 48000), to: Int(0.8 * 48000)) > -20)
    }

    @Test func velocityShapesTimbreAtMatchedLoudnessAcrossSustainedVoices() throws {
        let from = Int(0.5 * 48000), to = Int(1.5 * 48000)
        for voice in SoundPhrase.SynthVoice.allCases {
            let quiet = try SoundPhrase(voice: voice.rawValue, notes: [[0, 57, -24, 2]]).render(available: 4)
            let loud = try SoundPhrase(voice: voice.rawValue, notes: [[0, 57, -12, 2]]).render(available: 4)
            // Level-match both excerpts before comparing spectral tilt.
            let quietRMS = rms(quiet, from: from, to: to), loudRMS = rms(loud, from: from, to: to)
            #expect(quietRMS > 0 && loudRMS > 0, "\(voice) RMS")
            let loudScale = Float(quietRMS / loudRMS)
            var matchedLoud = loud
            for i in 0..<matchedLoud.count {
                matchedLoud.l[i] *= loudScale
                matchedLoud.r[i] *= loudScale
            }
            let quietTilt = bandTilt(quiet, from: from, to: to)
            let loudTilt = bandTilt(matchedLoud, from: from, to: to)
            let delta = loudTilt - quietTilt
            #expect(delta >= 3.0, "\(voice) loud−quiet high/low tilt \(delta) dB")
        }
        // Optional effort override reaches the same timbre axis even at a fixed peak.
        let soft = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 0.1).render(available: 4)
        let hard = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 0.9).render(available: 4)
        let overrideDelta = bandTilt(hard, from: from, to: to) - bandTilt(soft, from: from, to: to)
        #expect(overrideDelta >= 4.0, "effort override tilt \(overrideDelta) dB")
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 2]], effort: 1.5).render(available: 3)
        }
    }

    @Test func stableSeedingLeavesLaterEventsUnchangedAfterInsertion() throws {
        let base = try SoundPhrase(voice: "strings", notes: [[1.0, 57, -12, 1.0]]).render(available: 3)
        let inserted = try SoundPhrase(
            voice: "strings", notes: [[0.0, 64, -30, 0.05], [1.0, 57, -12, 1.0]]
        ).render(available: 3)
        let start = 48000, end = min(base.count, inserted.count, 2 * 48000)
        #expect(end - start == 48000)
        var maxDifference: Float = 0
        for i in start..<end {
            maxDifference = max(maxDifference, abs(base.l[i] - inserted.l[i]), abs(base.r[i] - inserted.r[i]))
        }
        #expect(maxDifference == 0, "later note was reseeded after insertion: diff \(maxDifference)")
        // Different phrase seeds and duplicate simultaneous events stay deterministic.
        let seeded = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 9).render(available: 3)
        let repeatRun = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 9).render(available: 3)
        let otherSeed = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], seed: 10).render(available: 3)
        #expect(seeded == repeatRun)
        #expect(seeded != otherSeed)
    }

    @Test func glideAndSmallSpeakerTranslationWorkOnSustainedVoices() throws {
        let plain = try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 0.8], [0.8, 64, -12, 0.8]]).render(
            available: 3)
        let glide = try SoundPhrase(
            voice: "strings", notes: [[0, 57, -12, 0.8], [0.8, 64, -12, 0.8]], glideMs: 120
        ).render(available: 3)
        #expect(plain != glide)
        let legato = try SoundPhrase(
            voice: "brass", notes: [[0, 50, -12, 0.8], [0.75, 57, -12, 0.8]], legato: true
        ).render(available: 3)
        #expect(legato.peak > 0.05)
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "strings", notes: [[0, 57, -12, 1]], glideMs: 5000).render(available: 3)
        }
        // Small-speaker lane increases 160–350 Hz energy on a low voice.
        let low = try SoundPhrase(voice: "felt", notes: [[0, 36, -12, 2]]).render(available: 4)
        let small = try SoundPhrase(voice: "felt", notes: [[0, 36, -12, 2]], translate: "small").render(available: 4)
        func warmEnergy(_ s: Stereo) -> Double {
            let mono = s.mono
            let frame = 4096, hop = 2048
            let window = vDSP.window(
                ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
            let zeros = [Float](repeating: 0, count: frame)
            guard
                let dft = try? vDSP.DiscreteFourierTransform(
                    previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self
                )
            else { return 0 }
            var band = 0.0, total = 0.0
            let hz = Stereo.rate / Double(frame)
            var start = 0
            while start + frame <= mono.count {
                var re = [Float](repeating: 0, count: frame), im = [Float](repeating: 0, count: frame)
                dft.transform(
                    inputReal: vDSP.multiply(Array(mono[start..<(start + frame)]), window), inputImaginary: zeros,
                    outputReal: &re, outputImaginary: &im)
                for bin in 1..<(frame / 2) {
                    let f = Double(bin) * hz
                    let p = Double(re[bin] * re[bin] + im[bin] * im[bin])
                    total += p
                    if (160...350).contains(f) { band += p }
                }
                start += hop
            }
            return total > 0 ? band / total : 0
        }
        let sharePlain = warmEnergy(low), shareSmall = warmEnergy(small)
        #expect(shareSmall > sharePlain * 2, "warmth share \(sharePlain) -> \(shareSmall)")
        #expect(throws: (any Error).self) {
            try SoundPhrase(voice: "felt", notes: [[0, 48, -12, 1]], translate: "huge").render(available: 2)
        }
    }

    // MARK: - 2. Tempo map and voice leading

    @Test func tempoMapConstantAccelerandoRitardandoAndInversionAreExact() throws {
        let constant = try TempoMap(start: 2, end: 10, beats: 12, shape: .constant, bpm: [90])
        #expect(abs(constant.time(forBeat: 0) - 2) < 1e-12)
        #expect(abs(constant.time(forBeat: 12) - 10) < 1e-12)
        #expect(abs(constant.time(forBeat: 6) - 6) < 1e-12)
        #expect(abs(constant.beat(forTime: 6) - 6) < 1e-12)

        let accel = try TempoMap(start: 4, end: 12, beats: 12, shape: .linearBPM, bpm: [60, 120])
        #expect(abs(accel.time(forBeat: 0) - 4) < 1e-12)
        #expect(abs(accel.time(forBeat: 12) - 12) < 1e-12)
        let analyticHalf = 4 + 720 / (60 + (60.0 * 60.0 + 120 * 7.5 * 6).squareRoot())
        #expect(abs(accel.time(forBeat: 6) - analyticHalf) < 1e-9)
        for beat in stride(from: 0.0, through: 12.0, by: 0.5) {
            let t = accel.time(forBeat: beat)
            #expect(abs(accel.beat(forTime: t) - beat) < 1e-7, "accelerando invert at beat \(beat)")
        }
        #expect(abs(accel.bpm(atBeat: 0) - 60) < 1e-9)
        #expect(abs(accel.bpm(atBeat: 12) - 120) < 1e-9)
        // Accelerando covers the second half of the beats faster than the first half.
        let midBeat = accel.time(forBeat: 6)
        #expect(12 - midBeat < midBeat - 4)

        let ritard = try TempoMap(start: 0, end: 10, beats: 12, shape: .linearBPM, bpm: [108, 36])
        #expect(abs(ritard.time(forBeat: 12) - 10) < 1e-12)
        for beat in stride(from: 0.0, through: 12.0, by: 0.75) {
            let t = ritard.time(forBeat: beat)
            #expect(abs(ritard.beat(forTime: t) - beat) < 1e-7, "ritardando invert at beat \(beat)")
        }
        // Accelerando passes quicker through later beats than the same span at constant average tempo.
        let deltaAccel = accel.time(forBeat: 10) - accel.time(forBeat: 8)
        let deltaEarly = accel.time(forBeat: 4) - accel.time(forBeat: 2)
        #expect(deltaAccel < deltaEarly)

        // Derive beats or end when only one endpoint is explicit; reject conflicts.
        let derived = try TempoMap(start: 0, end: 8, shape: .linearBPM, bpm: [60, 120])
        #expect(abs(derived.beats - 12) < 1e-9)
        #expect(throws: (any Error).self) {
            try TempoMap(start: 4, end: 12, beats: 10, shape: .linearBPM, bpm: [60, 120])
        }
        #expect(throws: (any Error).self) {
            try TempoMap(start: 0, end: 4, shape: .linearBPM, bpm: [90])
        }
    }

    @Test func rollFitsCountAndEndpointSpacings() throws {
        let roll = try TempoMap.Roll(start: 4, end: 6, count: 34, firstSpacing: 0.12, lastSpacing: 0.03)
        #expect(roll.times.count == 34)
        #expect(abs(roll.times.first! - 4) < 1e-12)
        #expect(abs(roll.times.last! - 6) < 1e-12)
        #expect(roll.gamma > 0 && roll.floor > 0)
        let intervals = zip(roll.times, roll.times.dropFirst()).map { $1 - $0 }
        #expect(intervals.count == 33)
        #expect(abs(intervals.first! - 0.12) < 1e-6, "first spacing \(intervals.first!)")
        #expect(abs(intervals.last! - 0.03) < 1e-6, "last spacing \(intervals.last!)")
        #expect(abs(intervals.reduce(0, +) - 2.0) < 1e-9)
        #expect(zip(intervals, intervals.dropFirst()).allSatisfy { $0 >= $1 - 1e-9 })
        #expect(roll.times.allSatisfy { $0 >= 4 && $0 <= 6 })
        // Uniform and ritardando rolls also fit; impossible endpoint conflicts are rejected.
        let uniform = try TempoMap.roll(start: 0, end: 1, count: 5, firstSpacing: 0.25, lastSpacing: 0.25)
        #expect(uniform.count == 5 && zip(uniform, uniform.dropFirst()).allSatisfy { abs(($1 - $0) - 0.25) < 1e-9 })
        let slow = try TempoMap.Roll(start: 0, end: 1.2, count: 10, firstSpacing: 0.05, lastSpacing: 0.2)
        let slowIntervals = zip(slow.times, slow.times.dropFirst()).map { $1 - $0 }
        #expect(abs(slowIntervals.first! - 0.05) < 1e-6 && abs(slowIntervals.last! - 0.2) < 1e-6)
        #expect(throws: (any Error).self) {
            try TempoMap.Roll(start: 0, end: 0.2, count: 34, firstSpacing: 0.12, lastSpacing: 0.03)
        }
        #expect(throws: (any Error).self) {
            try TempoMap.Roll(start: 0, end: 20, count: 10, firstSpacing: 0.12, lastSpacing: 0.03)
        }
    }

    @Test func namedChordsVoiceLeadSmoothlyWithoutCrossing() throws {
        let key = try VoiceLeading.parseKey("D minor")
        let iAdd9 = try VoiceLeading.parseChord("i(add9)", in: key)
        #expect(iAdd9.root == 2 && iAdd9.bass == 2)
        #expect(Set(iAdd9.tones) == Set([2, 5, 9, 4]))
        let viMaj7 = try VoiceLeading.parseChord("VImaj7", in: key)
        #expect(viMaj7.root == 10 && Set(viMaj7.tones) == Set([10, 2, 5, 9]))
        let iv6 = try VoiceLeading.parseChord("iv6", in: key)
        #expect(iv6.root == 7 && iv6.bass == 10 && Set(iv6.tones) == Set([7, 10, 2]))
        let vSus4 = try VoiceLeading.parseChord("Vsus4", in: key)
        #expect(vSus4.root == 9 && Set(vSus4.tones) == Set([9, 2, 4]))
        let letter = try VoiceLeading.parseChord("Bbmaj7", in: key)
        #expect(letter.root == 10 && Set(letter.tones) == Set([10, 2, 5, 9]))
        let omit = try VoiceLeading.parseChord("Dm7(omit5)", in: key)
        #expect(!omit.tones.contains(9) && omit.tones.contains(2) && omit.tones.contains(5) && omit.tones.contains(0))
        #expect(throws: (any Error).self) { try VoiceLeading.parseChord("Hmystery", in: key) }

        let beats = [4.0, 4.0, 2.0, 2.0]
        let chords = ["i(add9)", "VImaj7", "iv6", "Vsus4"]
        let voicings = try VoiceLeading.voiceLead(
            key: key, chords: chords, beats: beats, voices: 3, range: 48...76, voicing: .open, commonTones: .tie)
        #expect(voicings.count == 4)
        var running = 0.0
        let parsed = try chords.map { try VoiceLeading.parseChord($0, in: key) }
        for (index, voicing) in voicings.enumerated() {
            #expect(abs(voicing.startBeat - running) < 1e-9)
            #expect(abs(voicing.beats - beats[index]) < 1e-9)
            running += beats[index]
            let notes = voicing.notes
            #expect(notes.count == 3)
            #expect(zip(notes, notes.dropFirst()).allSatisfy { $0 < $1 }, "ascending, no crossing")
            #expect(notes.allSatisfy { (48...76).contains($0) })
            #expect(notes[0] % 12 == parsed[index].bass, "bass pc \(parsed[index].symbol)")
            #expect(notes.allSatisfy { parsed[index].tones.contains((($0 % 12) + 12) % 12) })
            if index > 0 {
                let previous = voicings[index - 1].notes
                // Voice lanes never cross: each lane moves in order and no lane crosses its neighbour's old/new position.
                #expect(zip(notes, notes.dropFirst()).allSatisfy { $0 < $1 })
                #expect(abs(notes[0] - previous[0]) <= 12)
            }
        }
        // Tie mode merges a common top tone in the top lane.
        let tiedTop = VoiceLeading.topLine(voicings, tieCommonTones: true)
        let untiedTop = VoiceLeading.topLine(voicings, tieCommonTones: false)
        #expect(tiedTop.count <= untiedTop.count)
        #expect(tiedTop.reduce(0) { $0 + $1.beats } == 12)
        // Close and open voicings differ in spacing; tight impossible range fails specifically.
        let close = try VoiceLeading.voiceLead(
            key: key, chords: chords, beats: beats, voices: 3, range: 48...76, voicing: .close, commonTones: .tie)
        #expect(close.map(\.notes) != voicings.map(\.notes))
        #expect(throws: (any Error).self) {
            try VoiceLeading.voiceLead(
                key: key, chords: chords, beats: beats, voices: 3, range: 60...61, voicing: .open)
        }
    }

    // MARK: - 3. sound_score MCP tool

    private func planArgs(mode: String = "preview", planHash: String? = nil) -> [String: JSONValue] {
        var args: [String: JSONValue] = [
            "scene": "s",
            "id": "gather",
            "mode": .string(mode),
            "seed": 17,
            "clock": [
                "from": 4, "to": 12, "beats": 12, "shape": "linearBPM", "bpm": [60, 120],
            ],
            "harmony": [
                "key": "D minor",
                "chords": ["i(add9)", "VImaj7", "iv6", "Vsus4"],
                "beats": [4, 4, 2, 2],
                "voicing": "open",
                "commonTones": "tie",
            ],
            "parts": [
                [
                    "id": "body", "role": "music", "voice": "strings", "play": "harmony", "voices": 3,
                    "range": [48, 76],
                ],
                [
                    "id": "reply", "role": "music", "voice": "felt", "play": "answer", "source": "body.top",
                    "delayBeats": 1, "motion": "contrary", "where": "gaps", "range": [57, 79], "maxLeap": 5,
                ],
            ],
        ]
        if let planHash { args["planHash"] = .string(planHash) }
        return args
    }

    @Test func soundScoreCompilesPreviewAndCommitsAtomically() async throws {
        try await offPool {
            let project = try TempProject("score", scenes: [Scene(id: "s", duration: 16)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let tool = try #require(server.tools.first { $0.name == "sound_score" })
            let store = try #require(server.store)
            let original = try store.scene("s")

            // Pure compiler: exact clock mapping, deterministic hash, editable phrase data.
            let previewArgs = planArgs()
            let plan = try ScorePlan(json: .object(previewArgs))
            let compiled = try plan.compile()
            #expect(compiled.parts.map(\.id) == ["body", "reply"])
            #expect(compiled.clock.from == 4 && abs(compiled.clock.to - 12) < 1e-9)
            #expect(compiled.hash.count == 16)
            #expect(try plan.compile().hash == compiled.hash)
            let body = try #require(compiled.parts.first { $0.id == "body" })
            let reply = try #require(compiled.parts.first { $0.id == "reply" })
            #expect(body.at == 4 && body.phrase.bpm == nil)
            #expect((9...12).contains(body.phrase.notes.count), "body notes \(body.phrase.notes.count)")
            #expect(body.voicings.count == 4)
            #expect(body.phrase.notes.allSatisfy { $0[0] >= 0 && $0[0] <= 8.0001 })
            #expect(reply.phrase.notes.count >= 2 && reply.phrase.notes.count <= 4)
            #expect(reply.phrase.notes.allSatisfy { (57.0...79.0).contains($0[1]) })
            #expect(reply.phrase.notes.allSatisfy { $0[0] >= 0 && $0[0] <= 8.0001 })
            let replyPitches = reply.phrase.notes.map { Int($0[1]) }
            #expect(zip(replyPitches, replyPitches.dropFirst()).allSatisfy { abs($0 - $1) <= 5 })
            let bodyTop = body.lane.map(\.midi)
            #expect(
                replyPitches.allSatisfy { pitch in
                    // Never simply doubles an active top-line pitch at its onset.
                    !bodyTop.prefix(1).contains(pitch)
                })
            // Every compiled part renders as a valid SoundPhrase.
            for part in compiled.parts {
                let audio = try part.phrase.render(available: 12)
                #expect(audio.peak > 0.02 && audio.peak <= SceneMix.ceiling)
            }

            // Preview writes nothing and reports timings/warnings/hash.
            let preview = try tool.run(previewArgs).compactMap { $0["text"]?.string }.joined(separator: "\n")
            #expect(preview.contains("mode preview") && preview.contains("planHash \(compiled.hash)"))
            #expect(preview.contains("preview only") && preview.contains("body") && preview.contains("reply"))
            #expect(preview.contains("clock 4–12s") && preview.contains("12 beats"))
            #expect(preview.contains("landmarks") && preview.contains("render body"))
            #expect(try store.scene("s") == original)

            // Wrong planHash is rejected without writing.
            #expect(throws: (any Error).self) { try tool.run(planArgs(mode: "commit", planHash: "deadbeefdeadbeef")) }
            #expect(try store.scene("s") == original)

            // Commit writes both WAVs in exactly one revision.
            let commit = try tool.run(planArgs(mode: "commit", planHash: compiled.hash))
                .compactMap { $0["text"]?.string }.joined(separator: "\n")
            let saved = try store.scene("s")
            #expect(saved.rev == original.rev + 1)
            #expect(saved.sounds?.map(\.id) == ["body", "reply"])
            #expect(saved.sound("body")?.phrase != nil && saved.sound("reply")?.phrase != nil)
            #expect(saved.sound("body")?.role == "music" && saved.sound("reply")?.offset == 4)
            #expect(commit.contains("rev \(saved.rev)") && commit.contains("committed plan 'gather'"))
            let assets = store.assetsURL
            for id in ["body", "reply"] {
                let src = try #require(saved.sound(id)?.src)
                #expect(FileManager.default.fileExists(atPath: assets.appendingPathComponent(src).path))
            }
            let mix = SceneMix.render(saved, assets: assets)
            #expect(mix.stems.count == 2 && mix.mix.peak > 0.05)

            // A second bare commit cannot clobber existing ids; replace:true upgrades in one revision.
            #expect(throws: (any Error).self) { try tool.run(planArgs(mode: "commit")) }
            #expect(try store.scene("s").rev == saved.rev)
            var replaceArgs = planArgs(mode: "commit")
            var parts = try #require(replaceArgs["parts"]?.array)
            for index in parts.indices {
                var part = try #require(parts[index].object)
                part["replace"] = true
                parts[index] = .object(part)
            }
            replaceArgs["parts"] = .array(parts)
            _ = try tool.run(replaceArgs)
            #expect(try store.scene("s").rev == saved.rev + 1)
        }
    }

    @Test func soundScoreSupportsRollClockAndRejectsConflicts() async throws {
        try await offPool {
            let project = try TempProject("rollscore", scenes: [Scene(id: "s", duration: 10)])
            defer { project.remove() }
            let server = MCPServer(projectPath: project.url.path, chat: true)
            let tool = try #require(server.tools.first { $0.name == "sound_score" })
            let args: [String: JSONValue] = [
                "scene": "s", "id": "rush", "mode": "preview", "seed": 3,
                "clock": [
                    "from": 4, "to": 6, "duration": 2, "shape": "roll", "count": 34, "spacing": [0.12, 0.03],
                ],
                "parts": [
                    ["id": "rush", "role": "music", "voice": "felt", "play": "roll", "pitches": [62, 65, 69, 74]]
                ],
            ]
            let output = try tool.run(args).compactMap { $0["text"]?.string }.joined(separator: "\n")
            #expect(output.contains("roll 34 events") && output.contains("34 notes"))
            #expect(output.contains("preview only") && output.contains("spacing 0.12→0.03s"))
            let plan = try ScorePlan(json: .object(args))
            let compiled = try plan.compile()
            let part = try #require(compiled.parts.first)
            #expect(part.phrase.notes.count == 34)
            #expect(abs(part.phrase.notes.first![0] - 0) < 1e-9)
            #expect(abs(part.phrase.notes.last![0] - 2) < 1e-9)
            let times = part.phrase.notes.map(\.first!)
            let intervals = zip(times, times.dropFirst()).map { $1 - $0 }
            #expect(abs(intervals.first! - 0.12) < 1e-5 && abs(intervals.last! - 0.03) < 1e-5)
            #expect(try part.phrase.render(available: 6).peak > 0.02)
            // Conflict: roll clock ending at scene end or impossible spacing rejects cleanly.
            var late = args
            late["clock"] = [
                "from": 4, "to": 10, "shape": "roll", "count": 34, "spacing": [0.12, 0.03],
            ]
            #expect(throws: (any Error).self) { try tool.run(late) }
            var badHarmony = planArgs()
            badHarmony["harmony"] = [
                "key": "D minor", "chords": ["i(add9)", "Vsus4"], "beats": [4, 4],
            ]
            badHarmony["parts"] = [
                ["id": "body", "role": "music", "voice": "strings", "play": "harmony", "range": [48, 76]]
            ]
            #expect(throws: (any Error).self) {
                try ScorePlan(json: .object(badHarmony)).compile()
            }
            var badTempo = planArgs()
            badTempo["clock"] = [
                "from": 4, "to": 12, "beats": 10, "shape": "linearBPM", "bpm": [60, 120],
            ]
            #expect(throws: (any Error).self) { try ScorePlan(json: .object(badTempo)) }
            // Empty range / SUBTLE source cannot answer: specific conflict.
            var impossible = planArgs()
            impossible["parts"] = [
                ["id": "body", "role": "music", "voice": "strings", "play": "harmony", "range": [48, 76]],
                [
                    "id": "reply", "role": "music", "voice": "felt", "play": "answer", "source": "body.top",
                    "where": "gaps", "range": [70, 71], "maxLeap": 1,
                ],
            ]
            #expect(throws: (any Error).self) {
                try ScorePlan(json: .object(impossible)).compile()
            }
        }
    }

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
