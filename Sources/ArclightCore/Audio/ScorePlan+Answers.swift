import Foundation

extension ScorePlan {
    func compileAnswer(
        _ part: Part, harmony: Harmony, map: TempoMap, sources: [String: CompiledPart]
    ) throws -> CompiledPart {
        guard let source = part.source else { throw ModelError.invalid("Answer part '\(part.id)' needs source.") }
        let lane = try sourceLane(source, for: part, in: sources, tied: harmony.ties == .tie)
        let range = try part.resolvedRange()
        let (candidates, warnings) = try answerRhythm(part, source: source, sourceLane: lane, totalBeats: map.beats)
        let notes = try answerPitches(part, range: range, candidates: candidates, sourceLane: lane, harmony: harmony)
        let rows = notes.map { note in
            let start = map.time(forBeat: note.startBeat) - map.start
            let end = map.time(forBeat: note.startBeat + note.beats) - map.start
            return part.noteRow(time: start, pitch: Double(note.midi), gate: max(0.01, end - start))
        }
        return try part.compiled(rows, at: clock.from, seed: seed + 17, range: range, lane: notes, warnings: warnings)
    }

    private func sourceLane(
        _ source: String, for part: Part, in sources: [String: CompiledPart], tied: Bool
    ) throws -> [VoiceLeading.LaneNote] {
        guard let dot = source.lastIndex(of: ".") else {
            throw ModelError.invalid("Answer source '\(source)' needs part.lane, e.g. \"body.top\".")
        }
        let sourceID = String(source[..<dot])
        let laneName = source[source.index(after: dot)...]
        guard let previous = sources[sourceID] else {
            throw ModelError.invalid(
                "Answer source part '\(sourceID)' not found before '\(part.id)' (or it has no line).")
        }
        let lane: [VoiceLeading.LaneNote]
        switch laneName {
        case "top": lane = previous.lane
        case "bass":
            // An answer is monophonic, so both names refer to the same lane.
            lane =
                previous.play == .answer
                ? previous.lane : VoiceLeading.bassLine(previous.voicings, tieCommonTones: tied)
        default: throw ModelError.invalid("Answer source lane must be .top or .bass, not '.\(laneName)'.")
        }
        guard !lane.isEmpty else { throw ModelError.invalid("Answer source '\(source)' has no notes.") }
        return lane
    }

    private func answerRhythm(
        _ part: Part, source: String, sourceLane: [VoiceLeading.LaneNote], totalBeats: Double
    ) throws -> (notes: [VoiceLeading.LaneNote], warnings: [String]) {
        let attacks = sourceLane.map(\.startBeat).sorted()
        var candidates: [VoiceLeading.LaneNote] = []
        var partWarnings: [String] = []
        for note in sourceLane {
            let onset = note.startBeat + part.delayBeats
            if onset < -1e-6 { continue }
            if onset >= totalBeats - 1e-6 {
                partWarnings.append(
                    "answer skipped after beat \(Format.number(onset.rounded(places: 3))): past harmony end"
                )
                continue
            }
            var duration = note.beats
            if part.whereGap == "gaps" {
                if attacks.contains(where: { abs($0 - onset) < 0.05 }) {
                    partWarnings.append(
                        "answer rests at beat \(Format.number(onset.rounded(places: 3))): source attacks there"
                    )
                    continue
                }
                let nextAttack = attacks.first(where: { $0 > onset + 1e-6 }) ?? totalBeats
                duration = min(duration, nextAttack - onset)
                if duration < 0.2 {
                    partWarnings.append(
                        "answer rests near beat \(Format.number(onset.rounded(places: 3))): no gap before next source attack"
                    )
                    continue
                }
            } else {
                duration = min(duration, totalBeats - onset)
                if duration < 0.05 { continue }
            }
            if candidates.contains(where: { abs($0.startBeat - onset) < 1e-6 }) { continue }
            candidates.append(
                VoiceLeading.LaneNote(startBeat: onset, beats: duration, midi: note.midi))
        }
        guard !candidates.isEmpty else {
            throw ModelError.invalid(
                "Answer part '\(part.id)' has no gap to answer in '\(source)'; reduce delayBeats or set where:\"all\"."
            )
        }
        return (candidates, partWarnings)
    }

    private func answerPitches(
        _ part: Part, range: ClosedRange<Double>, candidates: [VoiceLeading.LaneNote],
        sourceLane: [VoiceLeading.LaneNote], harmony: Harmony
    ) throws -> [VoiceLeading.LaneNote] {
        let low = Int(ceil(range.lowerBound)), high = Int(floor(range.upperBound))
        let pivot = Double(low + high) / 2
        var previous: Int?
        var answerNotes: [VoiceLeading.LaneNote] = []
        for candidate in candidates {
            let allowed = harmony.pitchClasses(at: candidate.startBeat)
            let activeSource = Set(
                sourceLane.filter {
                    $0.startBeat <= candidate.startBeat + 1e-6
                        && candidate.startBeat < $0.startBeat + $0.beats - 1e-6
                }.map(\.midi))
            let raw = 2 * pivot - Double(candidate.midi)
            var options: [(pitch: Int, cost: Double)] = []
            for pitch in low...high where allowed.contains(VoiceLeading.pitchClass(pitch)) {
                if activeSource.contains(pitch) { continue }
                if let previous, Double(abs(pitch - previous)) > part.maxLeap + 1e-9 { continue }
                let motionCost = previous.map { abs(Double(pitch - $0)) * 0.05 } ?? 0
                options.append((pitch, abs(Double(pitch) - raw) + motionCost))
            }
            guard let best = options.min(by: { ($0.cost, $0.pitch) < ($1.cost, $1.pitch) }) else {
                throw ModelError.invalid(
                    "Answer '\(part.id)' has no legal pitch at beat \(Format.number(candidate.startBeat.rounded(places: 3))) inside range \(low)…\(high) within maxLeap \(Format.number(part.maxLeap)); widen the range, move the source or raise maxLeap."
                )
            }
            answerNotes.append(
                VoiceLeading.LaneNote(
                    startBeat: candidate.startBeat, beats: candidate.beats, midi: best.pitch))
            previous = best.pitch
        }
        return answerNotes
    }
}

extension ScorePlan.Harmony {
    fileprivate func pitchClasses(at beat: Double) -> Set<Int> {
        var start = 0.0
        for (chord, length) in zip(parsedChords, beats) {
            let end = start + length
            if beat >= start - 1e-6 && beat < end - 1e-6 { return Set(chord.tones) }
            start = end
        }
        return Set(parsedKey.scale.map { VoiceLeading.pitchClass(parsedKey.tonic + $0) })
    }
}
