import Foundation

/// Named harmony parsing and bounded dynamic-programming voice leading.
public enum VoiceLeading {
    public enum Voicing: String, Sendable {
        case open, close
    }

    public enum CommonTones: String, Sendable {
        case tie, none
    }

    public struct Key: Equatable, Sendable {
        public let name: String
        public let tonic: Int
        public let minor: Bool

        public var scale: [Int] { minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11] }
    }

    public struct Chord: Equatable, Sendable {
        public let symbol: String
        public let root: Int
        public let bass: Int
        /// Unique pitch classes, ordered outward from the root.
        public let tones: [Int]
        /// Required pitch-class preference when there are fewer voices than tones.
        public let priority: [Int]
    }

    public struct VoicedChord: Equatable, Sendable {
        public let symbol: String
        public let startBeat: Double
        public let beats: Double
        /// Ascending MIDI pitches for the voices (index 0 is the lowest voice).
        public let notes: [Int]
        public let bass: Int
        public var top: Int { notes.last ?? bass }
    }

    public struct LaneNote: Equatable, Sendable {
        public var startBeat: Double
        public var beats: Double
        public var midi: Int
    }

    // MARK: - Bounded dynamic-programming voice leading

    private struct Candidate {
        var notes: [Int]
        var cost: Double
    }

    static func pitchClass(_ midi: Int) -> Int { ((midi % 12) + 12) % 12 }

    private static func staticCost(_ notes: [Int], style: Voicing, center: Double) -> Double {
        var cost = 0.0
        guard notes.count > 1 else { return 0 }
        let gaps = zip(notes, notes.dropFirst()).map { $1 - $0 }
        switch style {
        case .close:
            for gap in gaps {
                cost += Double(max(0, gap - 5)) * 2.5
                cost += Double(max(0, 2 - gap)) * 0.4
            }
            cost += Double(max(0, (notes.last! - notes.first!) - 16)) * 0.4
        case .open:
            for (index, gap) in gaps.enumerated() {
                let target = index == 0 ? 10 : 6
                cost += Double(max(0, target - gap)) * 1.4
                cost += Double(max(0, gap - target - 7)) * 0.35
            }
        }
        let mean = Double(notes.reduce(0, +)) / Double(notes.count)
        cost += abs(mean - center) * 0.06
        return cost
    }

    private static func candidates(
        for chord: Chord, voices: Int, range: ClosedRange<Int>, style: Voicing
    ) throws -> [Candidate] {
        let low = range.lowerBound, high = range.upperBound
        let center = Double(low + high) / 2
        let allowed = range.filter { chord.tones.contains(pitchClass($0)) }
        let required = Set(chord.priority.prefix(voices))
        var result: [Candidate] = []
        var notes: [Int] = []

        // Walk only ascending voicings. Stop when the remaining voices cannot cover
        // the missing tones, without materializing all combinations of upper notes.
        func search(from start: Int, missing: Set<Int>) {
            let remaining = voices - notes.count
            guard missing.count <= remaining, allowed.count - start >= remaining else { return }
            if remaining == 0 {
                result.append(Candidate(notes: notes, cost: staticCost(notes, style: style, center: center)))
                return
            }
            for i in start...(allowed.count - remaining) {
                let pitch = allowed[i], pc = pitchClass(pitch)
                if notes.isEmpty && pc != chord.bass { continue }
                if missing.count == remaining && !missing.contains(pc) { continue }
                var next = missing
                next.remove(pc)
                notes.append(pitch)
                search(from: i + 1, missing: next)
                notes.removeLast()
            }
        }
        search(from: 0, missing: required)
        guard !result.isEmpty else {
            throw ModelError.invalid(
                "No legal \(voices)-voice voicing for chord '\(chord.symbol)' in range \(low)…\(high); widen the range, change voices, or omit a tone."
            )
        }
        result.sort {
            if abs($0.cost - $1.cost) > 1e-9 { return $0.cost < $1.cost }
            return $0.notes.lexicographicallyPrecedes($1.notes)
        }
        return Array(result.prefix(64))
    }

    /// Voice-lead named chords inside a MIDI pitch range. Returns one voiced chord per input chord.
    public static func voiceLead(
        key: Key, chords: [String], beats: [Double], voices: Int, range: ClosedRange<Double>,
        voicing: Voicing = .open, commonTones: CommonTones = .tie, maxLeap: Double? = nil
    ) throws -> [VoicedChord] {
        let bounds = try voiceRange(range, voices: voices, count: chords.count, beats: beats)
        return try arrange(
            chords.map { try parseChord($0, in: key) }, beats: beats, voices: voices,
            range: bounds, voicing: voicing, commonTones: commonTones, maxLeap: maxLeap)
    }

    static func voiceRange(
        _ range: ClosedRange<Double>, voices: Int, count: Int, beats: [Double]
    ) throws -> ClosedRange<Int> {
        guard (2...6).contains(voices) else {
            throw ModelError.invalid("Voice leading needs 2…6 voices (received \(voices)).")
        }
        guard count > 0, count == beats.count else {
            throw ModelError.invalid("Harmony needs one beat length per chord.")
        }
        guard beats.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw ModelError.invalid("Harmony beats must be positive.")
        }
        guard let low = Int(exactly: ceil(range.lowerBound)), let high = Int(exactly: floor(range.upperBound)),
            low < high, low >= Int.min / 6, high <= Int.max / 6, high - low <= 60
        else {
            throw ModelError.invalid("Voice-leading range must be a MIDI span of 1…60 semitones.")
        }
        return low...high
    }

    static func arrange(
        _ chords: [Chord], beats: [Double], voices: Int, range: ClosedRange<Int>, voicing: Voicing,
        commonTones: CommonTones, maxLeap: Double? = nil
    ) throws -> [VoicedChord] {
        let pools = try chords.map { try candidates(for: $0, voices: voices, range: range, style: voicing) }
        let path = try lowestCostPath(pools, commonTones: commonTones, maxLeap: maxLeap)
        var cursor = 0.0
        return chords.indices.map { index in
            let notes = pools[index][path[index]].notes
            defer { cursor += beats[index] }
            return VoicedChord(
                symbol: chords[index].symbol, startBeat: cursor, beats: beats[index], notes: notes, bass: notes[0])
        }
    }

    private static func lowestCostPath(
        _ pools: [[Candidate]], commonTones: CommonTones, maxLeap: Double?
    ) throws -> [Int] {
        func transition(_ previous: Candidate, _ current: Candidate) -> Double? {
            var cost = 0.0
            var ties = 0
            for lane in current.notes.indices {
                let delta = abs(current.notes[lane] - previous.notes[lane])
                if let maxLeap, Double(delta) > maxLeap + 1e-9 { return nil }
                cost += Double(delta)
                if delta > 5 { cost += Double(delta - 5) * 2 }
                if delta == 0 { ties += 1 }
            }
            if commonTones == .tie { cost -= Double(ties) * 2 }
            return cost + current.cost
        }

        // Backtracking needs the winning predecessor per chord, but only the last row of costs.
        var costs = pools[0].map(\.cost)
        var parents = [[Int]](repeating: [], count: pools.count)
        for c in pools.indices.dropFirst() {
            var next = [Double](repeating: .infinity, count: pools[c].count)
            parents[c] = [Int](repeating: -1, count: pools[c].count)
            for j in pools[c].indices {
                for i in pools[c - 1].indices {
                    guard let step = transition(pools[c - 1][i], pools[c][j]) else { continue }
                    let total = costs[i] + step
                    if total < next[j] - 1e-9 {
                        next[j] = total
                        parents[c][j] = i
                    }
                }
            }
            costs = next
        }
        guard let final = costs.indices.min(by: { costs[$0] < costs[$1] }), costs[final].isFinite else {
            throw ModelError.invalid("No legal voice-leading path satisfies range and maxLeap constraints.")
        }
        var path = [Int](repeating: final, count: pools.count)
        for c in pools.indices.dropFirst().reversed() {
            path[c - 1] = parents[c][path[c]]
        }
        return path
    }

    /// String-friendly wrapper used by the score compiler.
    public static func solve(
        key: String, chords: [String], beats: [Double], voices: Int, range: ClosedRange<Int>,
        voicing: String = "open", commonTones: String = "tie", maxLeap: Double? = nil
    ) throws -> [VoicedChord] {
        guard let style = Voicing(rawValue: voicing) else {
            throw ModelError.invalid("voicing must be \"open\" or \"close\".")
        }
        let tied: CommonTones
        switch commonTones {
        case "tie": tied = .tie
        case "none", "rearticulate", "": tied = .none
        default: throw ModelError.invalid("commonTones must be \"tie\" or \"none\".")
        }
        return try voiceLead(
            key: try parseKey(key), chords: chords, beats: beats, voices: voices,
            range: Double(range.lowerBound)...Double(range.upperBound), voicing: style, commonTones: tied,
            maxLeap: maxLeap)
    }

    /// Top voice across the voiced chords, optionally merging repeated pitches into ties.
    public static func topLine(_ voicings: [VoicedChord], tieCommonTones: Bool = true) -> [LaneNote] {
        line(voicings, pitch: \.top, tieCommonTones: tieCommonTones)
    }

    public static func bassLine(_ voicings: [VoicedChord], tieCommonTones: Bool = true) -> [LaneNote] {
        line(voicings, pitch: \.bass, tieCommonTones: tieCommonTones)
    }

    private static func line(
        _ voicings: [VoicedChord], pitch: KeyPath<VoicedChord, Int>, tieCommonTones: Bool
    ) -> [LaneNote] {
        var out: [LaneNote] = []
        for chord in voicings {
            let pitch = chord[keyPath: pitch]
            if tieCommonTones, let last = out.last, last.midi == pitch,
                abs(last.startBeat + last.beats - chord.startBeat) < 1e-6
            {
                out[out.count - 1].beats += chord.beats
            } else {
                out.append(LaneNote(startBeat: chord.startBeat, beats: chord.beats, midi: pitch))
            }
        }
        return out
    }
}
