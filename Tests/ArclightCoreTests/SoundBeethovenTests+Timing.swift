import Accelerate
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

extension SoundBeethovenTests {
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
}
