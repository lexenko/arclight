import AVFoundation
import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct AudioPaletteTests {
    @Test func electricVoicesKeepPitchBoundsAndReleaseWithoutAnOffset() throws {
        for voice in [SoundPhrase.SynthVoice.guitar, .synthbass, .lead] {
            func phrase(_ pitch: Double, _ effort: Double) -> SoundPhrase {
                SoundPhrase(voice: voice.rawValue, notes: [[0, pitch, -14, 1.4]], effort: effort, seed: 11)
            }
            let range = voice.pitchRange
            for pitch in [range.lowerBound, range.upperBound] {
                let original = phrase(pitch, 1)
                let data = try JSONEncoder().encode(original)
                let restored = try JSONDecoder().decode(SoundPhrase.self, from: data)
                #expect(restored == original && restored.instrument.pitchRange == range)
                let audio = try original.render(available: 2)
                let replay = try restored.render(available: 2)
                #expect(audio.l == replay.l && audio.r == replay.r)
                #expect(audio.peak > 0.01 && audio.peak <= 0.2)
                #expect(audio.l.last == 0 && audio.r.last == 0)
                for samples in [audio.l, audio.r] {
                    let body = samples[960..<62400]
                    let mean = body.reduce(0.0) { $0 + Double($1) } / Double(body.count)
                    let rms = sqrt(body.reduce(0.0) { $0 + Double($1 * $1) } / Double(body.count))
                    #expect(abs(mean) < 0.015 * rms, "\(voice) at \(pitch) has a DC offset")
                }
                let quiet = try phrase(pitch, 0).render(available: 2)
                #expect(quiet.l != audio.l)
            }
            for pitch in [range.lowerBound - 1, range.upperBound + 1] {
                #expect(throws: ModelError.self) { try phrase(pitch, 0.5).render(available: 2) }
            }
        }
    }

    @Test func eachRecordedZoneRespondsToTouch() throws {
        let roots: [PlayedInstrument: [Int]] = [
            .upright: Array(stride(from: 37, through: 85, by: 4)),
            .arco: [36, 40, 43, 47, 50, 53],
            .spiccato: [36, 40, 43, 47, 50, 53, 57, 60, 62, 66, 69, 72, 76, 79, 83],
            .violins: [55, 59, 62, 66, 69, 72, 76, 79, 83],
            .horn: [43, 46, 50, 53, 57, 60],
            .nylon: Array(40...84).filter { ![42, 44, 46, 49, 51, 68].contains($0) },
            .steel: [40, 43, 46, 49, 52, 55, 58, 61, 64, 68, 71, 74, 77, 80, 83],
            .sax: Array(stride(from: 46, through: 78, by: 4)),
            .harmonica: [48, 52, 55, 60, 64, 67, 72, 76, 79, 84, 88, 91, 96],
            .vibraphone: [57, 60, 64, 67, 71, 74, 77, 81, 84, 88],
            .kalimba: [44, 46, 49, 51, 53, 55, 59, 61, 64, 65, 67, 71, 73, 74, 75, 78, 79],
        ]
        for voice in PlayedInstrument.allCases {
            let keys = try #require(roots[voice])
            for key in keys {
                let notes = [[0.0, Double(key), -16.0, 0.41]]
                func render(_ touch: Double) throws -> Stereo {
                    let phrase = SoundPhrase(voice: voice.rawValue, notes: notes, effort: touch, seed: 321)
                    return try phrase.render(available: 1)
                }
                let gentle = try render(0.15), firm = try render(0.92)
                for note in [gentle, firm] {
                    #expect(note.peak > 0.012 && note.peak <= 0.159)
                    #expect(note.l.allSatisfy(\.isFinite) && note.r.allSatisfy(\.isFinite))
                    #expect(!note.l.elementsEqual(note.r))
                    #expect(note.l.last == 0 && note.r.last == 0)
                }
                #expect(!gentle.l.elementsEqual(firm.l))
            }
            for key in [voice.pitchRange.lowerBound - 0.01, voice.pitchRange.upperBound + 0.01] {
                #expect(throws: ModelError.self) {
                    try SoundPhrase(voice: voice.rawValue, notes: [[0, key, -16]]).render(available: 2)
                }
            }
        }
    }

    @Test func switchingGuitarsPreservesTheWrittenPerformance() throws {
        let original = SoundPhrase(
            voice: "guitar", bpm: 96, notes: [[0, 40, -16, 0.4], [0.5, 60.5, -14, 0.35], [1, 84, -19, 0.6]],
            effort: 0.57, seed: 7)
        let electric = try original.render(available: 2)
        var prior = electric
        for voice in ["nylon", "steel"] {
            #expect(original.supportsVoice(voice))
            let recast = original.revoiced(voice)
            #expect(recast.revoiced("guitar") == original)
            let decoded = try JSONDecoder().decode(SoundPhrase.self, from: JSONEncoder().encode(recast))
            let audio = try decoded.render(available: 2)
            #expect(decoded == recast)
            #expect(!audio.l.elementsEqual(prior.l) && !audio.l.elementsEqual(electric.l))
            prior = audio
        }
        #expect(!original.supportsVoice("sax"))
    }

    @Test func shortBowsAlternateByPitchInPlaybackOrder() throws {
        let notes: [[Double]] = [
            [0, 57, -14, 0.16], [0.5, 60, -15, 0.16], [1, 57, -14, 0.16], [1.5, 60, -15, 0.16],
        ]
        func render(_ phrase: [[Double]]) throws -> Stereo {
            try SoundPhrase(voice: "spiccato", notes: phrase, effort: 0.86, seed: 132).render(available: 2)
        }
        let played = try render(notes)
        let reordered = try render([notes[3], notes[2], notes[0], notes[1]])
        #expect(played.l.elementsEqual(reordered.l) && played.r.elementsEqual(reordered.r))
        let alone = try render([notes[0], notes[2]])
        let range = 48000..<57600
        #expect(played.l[range].elementsEqual(alone.l[range]))
        #expect(!alone.l.prefix(9600).elementsEqual(alone.l[range]))
    }

    @Test func bothBowingDirectionsAreRecordedAtEveryDynamic() throws {
        for key in [36, 40, 43, 47, 50, 53, 57, 60, 62, 66, 69, 72, 76, 79, 83] {
            var cache: [URL: Stereo] = [:]
            for effort in [0.2, 0.9] {
                for stroke in 0...1 {
                    let sample = try PlayedInstrument.spiccato.render(
                        midi: Double(key), gate: 0.2, effort: effort, seed: 13, glideFrom: nil,
                        glideSeconds: 0, limit: 24000, cache: &cache, stroke: stroke)
                    #expect(sample.peak > 0 && sample.peak.isFinite)
                }
            }
            #expect(cache.count == 4)
        }
    }

    @Test func finitePerformancesAndLegatoAreRepeatable() throws {
        for (voice, pitch) in [("arco", 45.5), ("upright", 48.5)] {
            let q = SoundPhrase(
                voice: voice, notes: [[0, pitch, -18, 0.65], [0.65, pitch + 2, -20, 24]],
                legato: true, seed: -12)
            let x = try q.render(available: 25)
            let recipe = try JSONDecoder().decode(SoundPhrase.self, from: JSONEncoder().encode(q))
            let y = try recipe.render(available: 25)
            #expect(x.l.elementsEqual(y.l) && x.r.elementsEqual(y.r))
            #expect(x.duration < 16 && x.duration > 2)
            let clipped = try recipe.render(available: 0.82)
            #expect(clipped.count == 39360)
            #expect(clipped.l.last == 0)
        }
    }

    @Test func contactSelectionKeepsTimingAndMaterial() throws {
        let notes = (0..<8).map { [0.45 * Double($0 + 1), 0.0, -14.0] }
        for voice in ContactVoice.allCases {
            let take = try voice.prepare(notes: notes, effort: nil, seeds: Array(repeating: 8, count: notes.count))
            #expect(zip(take.starts, take.starts.dropFirst()).allSatisfy { $0 != $1 })
            func play(_ events: [[Double]], seed: Int) throws -> Stereo {
                try SoundPhrase(voice: voice.rawValue, notes: events, seed: seed).render(available: 4)
            }
            let a = try play(notes, seed: 17)
            let b = try play([[0, 0, -18]] + notes, seed: 17)
            #expect(a.l.dropFirst(18000).elementsEqual(b.l.dropFirst(18000)))
            #expect(a.l.prefix(21600 - take.contact).allSatisfy { $0 == 0 })
            #expect(a.l[21600..<23040].contains { abs($0) > 0.05 })
            let varied = try play(notes, seed: 79)
            #expect(!a.l.elementsEqual(varied.l))
            #expect(throws: ModelError.self) { try play([[0, -7, -14]], seed: 17) }
        }
        // Retain the legacy relative pitch contract on the original named recording.
        #expect(try SoundPhrase(voice: "foley-cover", notes: [[0, -7, -14]]).render(available: 2).peak > 0.1)
    }

    @Test func scoreUsesRecordedRangesAndRelativeContactTuning() throws {
        let roll: JSONValue = [
            "clock": ["from": 4, "to": 6, "shape": "roll", "count": 34, "spacing": [0.12, 0.03]],
            "parts": [["id": "first", "voice": "landing", "play": "roll", "role": "sfx"]],
        ]
        let plan = try ScorePlan(json: roll).compile()
        let part = try #require(plan.parts.first)
        #expect(part.phrase.notes.count == 34)
        #expect(part.phrase.notes.allSatisfy { $0[1] == 0 })
        let chord: JSONValue = [
            "clock": ["from": 0, "to": 8, "beats": 12, "shape": "linearBPM", "bpm": [60, 120]],
            "harmony": ["key": "D minor", "chords": ["i", "iv", "i"], "beats": [4, 4, 4]],
            "parts": [["id": "bow", "voice": "arco", "voices": 2]],
        ]
        let compiled = try ScorePlan(json: chord).compile()
        let bow = try #require(compiled.parts.first)
        #expect(!bow.phrase.notes.isEmpty)
        #expect(bow.phrase.notes.allSatisfy { PlayedInstrument.arco.pitchRange.contains($0[1]) })
    }

    @Test func frictionAndRotatingMotorAreSeededAndBounded() throws {
        #expect(try #require(ContactBank.rotor).count > 48000)
        for preset in [SoundSynth.Preset.drag, .rotor] {
            for pitch in [-24.0, 0.0, 24.0] {
                let a = SoundSynth.render(preset, duration: 0.45, pitch: pitch, seed: 41)
                let b = SoundSynth.render(preset, duration: 0.45, pitch: pitch, seed: 42)
                #expect(a.count == 21600 && a.first == 0 && a.last == 0)
                #expect(a.allSatisfy { $0.isFinite && abs($0) <= 0.891 })
                #expect(!a.elementsEqual(b))
                #expect(a.elementsEqual(SoundSynth.render(preset, duration: 0.45, pitch: pitch, seed: 41)))
            }
        }
    }

    @Test func distanceLeavesDirectArrivalInPlaceAndDampsHighFrequencies() throws {
        var ref = AudioRef(src: "impulse.wav")
        ref.space = "distance"
        #expect(ClipFX(ref) == nil)
        ref.reverb = 0.85
        let effect = try #require(ClipFX(ref))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for hz in [44100.0, 48000.0] {
            let source = root.appendingPathComponent(ref.src)
            let out = root.appendingPathComponent("\(Int(hz)).caf")
            var samples = [Float](repeating: 0, count: 4101)
            samples[4095] = 0.9
            try AudioFiles.writeWAV(samples, sampleRate: hz, to: source)
            try effect.render(source, to: out)
            let result = try AVAudioFile(forReading: out)
            #expect(result.length == Int64(samples.count + Int(hz * effect.tail)))
            let buffer = try #require(try AudioFiles.readAll(result))
            let data = try #require(buffer.floatChannelData)
            let l = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
            #expect(l.prefix(4095).allSatisfy { $0 == 0 })
            #expect(l[4095] > 0 && l[4095] < 0.2)
            #expect(l.dropFirst(4200).contains { abs($0) > 0.0001 })
            #expect(l.suffix(400).allSatisfy { abs($0) < 0.000001 })
            func gain(_ frequency: Double) -> Float {
                var space = SourceDistance(rate: hz, amount: 0.85)
                var power: Float = 0
                for i in 0..<10000 {
                    let x = Float(sin(2 * .pi * frequency * Double(i) / hz))
                    let y = space.process(x, x).0
                    power += y * y
                }
                return power
            }
            #expect(gain(11000) < 0.45 * gain(240))
        }
    }

    @Test func searchDistinguishesInstrumentsFromOneShotRecordings() async throws {
        let library = SoundLibrary()
        #expect(try await library.search("rubber squeak", source: .local).isEmpty)
        #expect(SoundLibrary.proxies(for: "rubber squeak").first?.id == "foley-strain")
        #expect(SoundLibrary.proxyGroups(for: "rubber squeak").count == 1)
        #expect(SoundLibrary.proxyGroups(for: "bounce").first?.offlineHint?.contains("bounce") == true)
        #expect(SoundLibrary.proxyGroups(for: "fan").first?.offlineHint?.contains("rotor") == true)
        let slide = try await library.search("slide", source: .local)
        #expect(slide.contains { $0.id == "foley-glide" })
        #expect(SoundLibrary.gestureHint(for: "thud", items: [])?.contains("landing") == true)
        #expect(SoundLibrary.gestureHint(for: "score", items: [])?.contains("upright") == true)
    }

    @Test func listeningChecksRespectTheSelectedWindowAndSimultaneousNotes() throws {
        var ref = AudioRef(src: "bars.wav")
        ref.role = "music"
        ref.offset = 1
        let audio = Stereo(count: 3 * 48000)
        func note(_ ref: AudioRef, from: Double? = nil, to: Double? = nil) throws -> String? {
            let stem = try #require(SceneMix.stem(ref, file: audio, duration: 6))
            return SoundAudit.timbreComparison([stem], from: from, to: to)
        }
        let notes = (0..<8).map { [Double($0) * 0.2, Double(60 + $0), -12.0] }
        ref.phrase = SoundPhrase(voice: "marimba", notes: notes)
        let comparison = try #require(try note(ref))
        #expect(comparison.contains("marimba") && !comparison.contains("upright"))
        #expect(try note(ref, from: 2, to: 3) == nil)
        ref.phrase = SoundPhrase(voice: "upright", notes: notes)
        #expect(try note(ref)?.contains("evenly spaced") == true)
        ref.phrase = SoundPhrase(voice: "marimba", notes: notes, dynamics: [[0, 0.25], [2, 1]])
        #expect(try note(ref) == nil)
        var swing = notes
        var accents = notes
        for i in stride(from: 1, to: notes.count, by: 2) {
            swing[i][0] += 0.06
            accents[i][2] -= 4
        }
        for shaped in [swing, accents] {
            ref.phrase = SoundPhrase(voice: "marimba", notes: shaped)
            #expect(try note(ref) == nil)
        }
        ref.phrase = SoundPhrase(voice: "marimba", notes: notes.map { [0, $0[1], $0[2]] })
        #expect(try note(ref) == nil)
        ref.role = "sfx"
        ref.phrase = SoundPhrase(voice: "bounce", notes: notes.map { [$0[0], 0, -18] })
        #expect(try note(ref)?.contains("bounce") == true)
        #expect(try note(ref, from: 2, to: 3) == nil)
        ref.phrase = nil
        ref.length = 0.32
        ref.pitch = -7
        #expect(try note(ref)?.contains("pitch 0") == true)
        ref.gain = 0
        #expect(try note(ref) == nil)
    }
}
