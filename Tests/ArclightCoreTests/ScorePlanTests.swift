import Testing

@testable import ArclightCore

struct ScorePlanTests {
    @Test func previewIdentityAndLaneDependenciesSurviveReordering() throws {
        // An answer can precede its harmony source. Later answers can reuse its bass lane.
        let request: JSONValue = [
            "seed": 22, "clock": ["beats": 12, "bpm": 120],
            "harmony": ["key": "D minor", "chords": ["i(add9)", "VImaj7", "iv6", "Vsus4"], "beats": [4, 4, 2, 2]],
            "parts": [
                [
                    "id": "reply", "voice": "felt", "play": "answer", "source": "body.top", "delayBeats": 1,
                    "range": [57, 79],
                ],
                ["id": "body", "voice": "strings", "range": [48, 76], "pan": -0.1, "attack": 0.2],
                [
                    "id": "echo", "voice": "strings", "play": "answer", "source": "reply.bass",
                    "delayBeats": 0.25, "where": "all", "range": [42, 70], "maxLeap": 24,
                ],
            ],
        ]
        let result = try ScorePlan(json: request).compile()
        #expect(result.parts.map(\.id) == ["reply", "body", "echo"])
        #expect(result.parts.map(\.phrase.seed) == [39, 22, 39])
        #expect(result.hash == "f23ffa76d7b3583e")
        #expect(result.parts[1].phrase.notes.allSatisfy { $0.suffix(2) == [-0.1, 0.2] })
        #expect(result.parts[2].lane.first?.startBeat == 1.25)
    }

    @Test func publicHarmonyNamesMatchTheResolvedPlanAfterParsingLegacyOptions() throws {
        let request: JSONValue = [
            "clock": ["beats": 2, "bpm": 120],
            "harmony": [
                "key": "C major", "chords": ["I", "V"], "beats": [1, 1],
                "commonTones": "rearticulate", "voicing": "close",
            ],
            "parts": [["id": "test", "voice": "felt"]],
        ]
        let plan = try ScorePlan(json: request)
        let harmony = try #require(plan.harmony)
        #expect(harmony.voicing == "close" && harmony.style == .close)
        #expect(harmony.commonTones == "none" && harmony.ties == .none)
        #expect(harmony.parsedChords.count == harmony.chords.count)
    }

    @Test func rollEndIsLastContactAndSeedsFollowRequestOrder() throws {
        let request: JSONValue = [
            "seed": 22, "clock": ["shape": "roll", "from": 0, "to": 3, "count": 4, "spacing": 1],
            "parts": [
                ["id": "roll", "voice": "knock", "pattern": [0, 0.5, -1]],
                ["id": "other", "voice": "felt", "pitches": [50, 52], "gate": 0.2],
            ],
        ]
        let result = try ScorePlan(json: request).compile()
        #expect(result.hash == "dff01c1456465223")
        #expect(result.parts.map(\.phrase.seed) == [53, 84])
        #expect(result.parts.map(\.sceneEnd) == [3, 3])
        #expect(result.parts[0].warnings == ["pattern cycle (3) does not divide 4 events"])
        #expect(result.parts[1].phrase.notes.last == [3, 52, -15, 0.2])
    }

    @Test func strictNumbersAndNullDefaultsKeepFieldDiagnostics() throws {
        let request: JSONValue = [
            "id": .null, "seed": .null,
            "clock": ["shape": "roll", "to": 1, "count": 2, "spacing": 1],
            "parts": [["id": "hit", "voice": "latch", "pattern": .null, "gain": .null]],
        ]
        let plan = try ScorePlan(json: request)
        #expect(plan.id == "score" && plan.seed == 1)
        #expect(plan.parts.first?.mixFields.isEmpty == true)
        for invalid in [JSONValue.bool(true), "1", .number(.infinity), .null] {
            let error = #expect(throws: ModelError.self) {
                try ScorePlan(json: ["clock": ["bpm": [60, invalid], "shape": "linearBPM"]])
            }
            #expect(error?.description == "clock.bpm[1] needs a finite number.")
            let arcError = #expect(throws: ModelError.self) {
                try SoundArc(json: ["turns": [["from": 0, "to": invalid]]])
            }
            #expect(arcError?.description == "arc.turns[0].to needs a finite number.")
        }
    }

    @Test func unrepresentableRollPitchesAndTimesAreRejected() throws {
        let clock: JSONValue = ["shape": "roll", "to": 1, "count": 2, "spacing": 1]
        let extreme: JSONValue = ["shape": "roll", "to": 1e20, "count": 2, "spacing": 1e20]
        for (timing, pitch) in [(clock, 1e20), (clock, 1e17), (extreme, 0.0)] {
            let part: JSONValue = ["id": "hit", "voice": "kick", "pitch": .number(pitch)]
            let plan = try ScorePlan(json: ["clock": timing, "parts": [part]])
            #expect(throws: ModelError.self) { try plan.compile() }
        }
    }

    @Test func windowsUseTheSameBoundsWithFieldSpecificErrors() throws {
        for name in ["required", "turns", "foreground"] {
            let entries: JSONValue = [["from": 0, "to": 1, "id": "first"], ["from": 2, "to": 2, "id": "second"]]
            let error = #expect(throws: ModelError.self) { try SoundArc(json: .object([name: entries])) }
            #expect(error?.description == "arc.\(name)[1] needs 0 ≤ from < to.")
        }
        let arc = try SoundArc(json: [
            "music": "score", "turns": [["from": 0, "to": 1, "quiet": .null, "marker": .null]],
            "motifs": [.null, ["id": "", "parts": []], ["id": "ok", "parts": ["first", "second"]]],
        ])
        #expect(arc.turns == [SoundArc.Turn(from: 0, to: 1)])
        #expect(arc.motifs == [SoundArc.Motif(id: "ok", parts: ["first", "second"])])
        #expect(arc.effectiveRequirements(sceneDuration: 2) == [SoundArc.Required(from: 0, to: 2)])
    }

    @Test func chordModifiersAndInversionsKeepTheirDistinctMeanings() throws {
        let key = try VoiceLeading.parseKey("C major")
        let borrowed = try VoiceLeading.parseChord("Cmaj7(no5, add9)/D", in: key)
        #expect(borrowed.bass == 2)
        #expect(borrowed.tones == [0, 4, 11, 2])
        #expect(try VoiceLeading.parseChord("C9", in: key).tones == [0, 4, 7, 10, 2])
        #expect(try VoiceLeading.parseChord("C(9)", in: key).tones == [0, 4, 7, 2])
        #expect(try VoiceLeading.parseChord("I6", in: key).bass == 4)
        #expect(try VoiceLeading.parseChord("C6", in: key).tones == [0, 4, 7, 9])
        #expect(throws: ModelError.self) { try VoiceLeading.parseChord("I64(no5)", in: key) }
    }

    @Test func shortExtensionsAndNonNoteCharactersCannotTrap() throws {
        let key = try VoiceLeading.parseKey("C")
        #expect(try VoiceLeading.parseChord("Cadd6", in: key).tones == [0, 4, 7, 9])
        #expect(try VoiceLeading.parseChord("Cadd6no5", in: key).tones == [0, 4, 9])
        #expect(try VoiceLeading.parseChord("Cadd13", in: key).tones == [0, 4, 7, 9])
        // Uppercasing this single character yields two characters.
        #expect(throws: ModelError.self) { try VoiceLeading.parseKey("ß") }
        #expect(throws: ModelError.self) { try VoiceLeading.parseChord("ß", in: key) }
        #expect(throws: ModelError.self) { try VoiceLeading.parseChord("C/ß", in: key) }
    }

    @Test func voiceSearchHandlesSingleChordsAndUnavailableTransitions() throws {
        let key = try VoiceLeading.parseKey("C")
        let one = try VoiceLeading.voiceLead(
            key: key, chords: ["C13"], beats: [1], voices: 6, range: 36...96)
        #expect(one.count == 1)
        #expect(one[0].notes.count == 6)
        #expect(one[0].notes.map { $0 % 12 }.sorted() == [0, 2, 4, 5, 7, 10])
        #expect(throws: ModelError.self) {
            try VoiceLeading.voiceLead(
                key: key, chords: ["C", "F#"], beats: [1, 1], voices: 3, range: 48...76, maxLeap: 0)
        }
        #expect(throws: ModelError.self) {
            try VoiceLeading.voiceLead(key: key, chords: ["C"], beats: [1], voices: 3, range: 48...Double.infinity)
        }
    }

    @Test func tiesRequireContiguousChordsOnEachLane() {
        let chords = [0.0, 1.0, 3.0].map {
            VoiceLeading.VoicedChord(symbol: "C", startBeat: $0, beats: 1, notes: [48, 64], bass: 48)
        }
        #expect(VoiceLeading.topLine(chords).map(\.beats) == [2, 1])
        #expect(VoiceLeading.bassLine(chords).map(\.beats) == [2, 1])
        #expect(VoiceLeading.topLine(chords, tieCommonTones: false).map(\.midi) == [64, 64, 64])
        #expect(VoiceLeading.bassLine(chords, tieCommonTones: false).map(\.midi) == [48, 48, 48])
    }
}
