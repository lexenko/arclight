import Foundation

extension ScorePlan {
    public func compile() throws -> Result {
        let compiled: [CompiledPart]
        if let harmony, let map = clock.tempo {
            compiled = try compileHarmony(harmony, map: map)
        } else if let roll = clock.roll {
            compiled = try parts.enumerated().map { index, part in
                try compileRoll(part, roll: roll, seed: seed + 31 * (index + 1))
            }
        } else {
            throw ModelError.invalid("Clock has no tempo map or roll.")
        }
        return Result(
            id: id, seed: seed, hash: try planHash(compiled), clock: clock, harmony: harmony, parts: compiled,
            warnings: [])
    }

    private func compileHarmony(_ harmony: Harmony, map: TempoMap) throws -> [CompiledPart] {
        guard abs(harmony.totalBeats - map.beats) <= max(0.02, map.beats * 0.001) else {
            throw ModelError.invalid(
                "Harmony beats (\(Format.number(harmony.totalBeats))) do not match clock beats (\(Format.number(map.beats)))."
            )
        }
        // Any harmony part may be referenced, but answers can only refer to earlier answers.
        var compiled: [String: CompiledPart] = [:]
        for part in parts where part.play == .harmony {
            let range = try part.resolvedRange()
            let bounds = try VoiceLeading.voiceRange(
                range, voices: part.voices, count: harmony.chords.count, beats: harmony.beats)
            let voicings = try VoiceLeading.arrange(
                harmony.parsedChords, beats: harmony.beats, voices: part.voices, range: bounds,
                voicing: harmony.style, commonTones: harmony.ties)
            let tied = harmony.ties == .tie
            let rows = part.harmonyRows(voicings, map: map, tied: tied)
            compiled[part.id] = try part.compiled(
                rows, at: clock.from, seed: seed, range: range,
                lane: VoiceLeading.topLine(voicings, tieCommonTones: tied),
                voicings: voicings)
        }
        for part in parts where part.play == .answer {
            compiled[part.id] = try compileAnswer(part, harmony: harmony, map: map, sources: compiled)
        }
        // Reports, hashes and the saved scene all use request order, regardless of dependency order.
        return try parts.map { part in
            guard let result = compiled[part.id] else {
                throw ModelError.invalid("Unsupported part play for \(part.id).")
            }
            return result
        }
    }

    private func compileRoll(_ part: Part, roll: TempoMap.Roll, seed: Int) throws -> CompiledPart {
        guard part.play == .roll else { throw ModelError.invalid("Roll clock parts must use play: roll.") }
        let times = roll.times.map { $0 - clock.from }
        let base = part.pitch ?? (ContactVoice(rawValue: part.voice) == nil ? 60 : 0)
        let playable = part.playableRange
        var rows: [[Double]] = []
        var lane: [VoiceLeading.LaneNote] = []
        for index in times.indices {
            let pitch: Double
            if let pitches = part.pitches {
                pitch = pitches[index % pitches.count]
            } else if let pattern = part.pattern {
                pitch = base + pattern[index % pattern.count]
            } else {
                pitch = base
            }
            if let playable, !playable.contains(pitch) {
                throw ModelError.invalid(
                    "Roll part '\(part.id)' event \(index + 1) pitch \(Format.number(pitch)) is outside \(part.voice) range \(Int(playable.lowerBound))…\(Int(playable.upperBound))."
                )
            }
            guard let midi = Int(exactly: pitch.rounded()) else {
                throw ModelError.invalid("Roll part '\(part.id)' event \(index + 1) pitch is out of range.")
            }
            let local = index < times.count - 1 ? times[index + 1] - times[index] : roll.lastSpacing
            let gate = part.gate ?? min(0.4, max(0.03, local * 2.2))
            rows.append(part.noteRow(time: times[index], pitch: pitch, gate: gate))
            lane.append(VoiceLeading.LaneNote(startBeat: Double(index), beats: 1, midi: midi))
        }
        var warnings: [String] = []
        if let pitches = part.pitches, roll.count % pitches.count != 0 {
            warnings.append("pitch cycle (\(pitches.count)) does not divide \(roll.count) events")
        }
        if let pattern = part.pattern, roll.count % pattern.count != 0 {
            warnings.append("pattern cycle (\(pattern.count)) does not divide \(roll.count) events")
        }
        return try part.compiled(
            rows, at: clock.from, seed: seed, range: part.range ?? playable ?? 0...127, lane: lane, warnings: warnings)
    }
}

extension ScorePlan.Part {
    var playableRange: ClosedRange<Double>? {
        if ContactVoice(rawValue: voice) != nil { return -1...1 }
        return SoundPhrase.SynthVoice(rawValue: voice)?.pitchRange ?? PlayedInstrument(rawValue: voice)?.pitchRange
    }

    func resolvedRange() throws -> ClosedRange<Double> {
        if let range {
            if let instrument = PlayedInstrument(rawValue: voice),
                !instrument.pitchRange.contains(range.lowerBound) || !instrument.pitchRange.contains(range.upperBound)
            {
                throw ModelError.invalid("Part '\(id)' exceeds the playable range of \(voice).")
            }
            guard range.upperBound - range.lowerBound >= 1 else {
                throw ModelError.invalid("Part '\(id)' range must span at least one semitone.")
            }
            return range
        }
        if let playableRange { return playableRange }
        if play == .answer { return 48...84 }
        throw ModelError.invalid("Part '\(id)' needs a range [low, high] for voice-leading.")
    }

    func noteRow(time: Double, pitch: Double, gate: Double) -> [Double] {
        var row = [time, pitch, peak, gate]
        if let attack, attack > 0 {
            row += [pan, attack]
        } else if pan != 0 {
            row.append(pan)
        }
        return row
    }

    func compiled(
        _ rows: [[Double]], at start: Double, seed: Int, range: ClosedRange<Double>, lane: [VoiceLeading.LaneNote],
        voicings: [VoiceLeading.VoicedChord] = [], warnings: [String] = []
    ) throws -> ScorePlan.CompiledPart {
        guard rows.count <= SoundPhrase.maximumNotes else {
            if play == .answer { throw ModelError.invalid("Part '\(id)' exceeds \(SoundPhrase.maximumNotes) notes.") }
            let kind = play == .roll ? "Roll part" : "Part"
            throw ModelError.invalid(
                "\(kind) '\(id)' expands to \(rows.count) notes, over the \(SoundPhrase.maximumNotes)-note part limit.")
        }
        // Roll clocks end on the final contact. Harmonic parts include the full gate.
        let end = play == .roll ? rows.last?.first : rows.lazy.map { $0[0] + $0[3] }.max()
        let phrase = SoundPhrase(voice: voice, notes: rows, translate: translate, seed: seed)
        return ScorePlan.CompiledPart(
            id: id, role: role, voice: voice, play: play, replace: replace, at: start, phrase: phrase, peak: peak,
            range: range, sceneStart: start + (rows.first?.first ?? 0), sceneEnd: start + (end ?? 0),
            warnings: warnings, lane: lane, voicings: voicings, extra: mixFields)
    }

    fileprivate func harmonyRows(_ voicings: [VoiceLeading.VoicedChord], map: TempoMap, tied: Bool) -> [[Double]] {
        struct Pending {
            let time: Double
            let pitch: Double
            var gate: Double
        }
        var pending: [Pending] = []
        var lanesByVoice: [Int: Int] = [:]
        for voicing in voicings {
            let start = map.time(forBeat: voicing.startBeat) - map.start
            let end = map.time(forBeat: voicing.startBeat + voicing.beats) - map.start
            for (laneIndex, pitch) in voicing.notes.enumerated() {
                if tied, let existing = lanesByVoice[laneIndex], pending[existing].pitch == Double(pitch),
                    abs(pending[existing].time + pending[existing].gate - start) < 1e-4
                {
                    pending[existing].gate = end - pending[existing].time
                } else {
                    pending.append(Pending(time: start, pitch: Double(pitch), gate: max(0.005, end - start)))
                    lanesByVoice[laneIndex] = pending.count - 1
                }
            }
        }
        pending.sort {
            if abs($0.time - $1.time) > 1e-9 { return $0.time < $1.time }
            return $0.pitch < $1.pitch
        }
        return pending.map { noteRow(time: $0.time, pitch: $0.pitch, gate: $0.gate) }
    }
}
