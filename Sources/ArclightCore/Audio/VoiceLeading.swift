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

    // MARK: - Key and chord parsing

    private static let letterPitch: [Character: Int] = [
        "C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11,
    ]
    private static let romans: [String: Int] = [
        "i": 1, "ii": 2, "iii": 3, "iv": 4, "v": 5, "vi": 6, "vii": 7,
    ]

    private static func mod12(_ x: Int) -> Int { ((x % 12) + 12) % 12 }

    public static func parseKey(_ text: String) throws -> Key {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        guard let first = chars.first, let base = letterPitch[Character(first.uppercased())] else {
            throw ModelError.invalid("Unknown key '\(text)'. Use e.g. \"D minor\" or \"Bb major\".")
        }
        var index = 1
        var accidental = 0
        while index < chars.count,
            chars[index] == "#" || chars[index] == "♯" || chars[index] == "b" || chars[index] == "♭"
        {
            accidental += (chars[index] == "#" || chars[index] == "♯") ? 1 : -1
            index += 1
        }
        let rest = String(chars[index...]).trimmingCharacters(in: .whitespaces).lowercased()
        let minor: Bool
        if rest.isEmpty || rest == "maj" || rest == "major" || rest.hasPrefix("maj") {
            minor = false
        } else if rest == "m" || rest == "min" || rest == "minor" || rest.hasPrefix("min") || rest == "-" {
            minor = true
        } else {
            throw ModelError.invalid("Unknown key mode '\(text)'. Use major or minor.")
        }
        return Key(name: trimmed, tonic: mod12(base + accidental), minor: minor)
    }

    public static func parse(_ key: String) throws -> Key { try parseKey(key) }

    private static func notePitchClass(_ text: String) throws -> Int {
        let chars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let first = chars.first, let base = letterPitch[Character(first.uppercased())] else {
            throw ModelError.invalid("Unknown bass note '\(text)'.")
        }
        var accidental = 0
        for c in chars.dropFirst() {
            if c == "#" || c == "♯" { accidental += 1 } else if c == "b" || c == "♭" { accidental -= 1 }
        }
        return mod12(base + accidental)
    }

    private enum Quality {
        case major, minor, diminished, augmented, sus2, sus4

        var intervals: [Int] {
            switch self {
            case .major: return [0, 4, 7]
            case .minor: return [0, 3, 7]
            case .diminished: return [0, 3, 6]
            case .augmented: return [0, 4, 8]
            case .sus2: return [0, 2, 7]
            case .sus4: return [0, 5, 7]
            }
        }
    }

    public static func parseChord(_ symbol: String, in key: Key) throws -> Chord {
        let original = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { throw ModelError.invalid("Empty chord symbol.") }
        var body = original
        var slashBass: Int?
        if let slash = body.lastIndex(of: "/") {
            let bassText = String(body[body.index(after: slash)...])
            if let pc = try? notePitchClass(bassText) {
                slashBass = pc
                body = String(body[..<slash]).trimmingCharacters(in: .whitespaces)
            }
        }
        // Pull parenthetical modifiers out, e.g. i(add9) or Dm7(omit5).
        var base = ""
        var modifiers: [String] = []
        var inside = ""
        var depth = 0
        for ch in body {
            if ch == "(" {
                depth += 1
                if depth == 1 { inside = "" } else { inside.append(ch) }
            } else if ch == ")" {
                if depth == 1 {
                    modifiers.append(inside.trimmingCharacters(in: .whitespaces).lowercased())
                }
                depth = max(0, depth - 1)
            } else if depth > 0 {
                inside.append(ch)
            } else {
                base.append(ch)
            }
        }
        guard depth == 0, !base.isEmpty else {
            throw ModelError.invalid("Unbalanced chord symbol '\(original)'.")
        }

        // Leading accidentals belong to the root (bVII, #iv).
        let chars = Array(base)
        var cursor = 0
        var accidental = 0
        while cursor < chars.count,
            chars[cursor] == "b" || chars[cursor] == "#" || chars[cursor] == "♭" || chars[cursor] == "♯"
        {
            accidental += (chars[cursor] == "#" || chars[cursor] == "♯") ? 1 : -1
            cursor += 1
        }
        guard cursor < chars.count else {
            throw ModelError.invalid("Unrecognized chord '\(original)'.")
        }
        let afterAccidentals = String(chars[cursor...])
        // Roman numeral prefix uses only I, V, i, v.
        var romanEnd = afterAccidentals.startIndex
        while romanEnd < afterAccidentals.endIndex, "IViv".contains(afterAccidentals[romanEnd]) {
            romanEnd = afterAccidentals.index(after: romanEnd)
        }
        let romanRaw = String(afterAccidentals[afterAccidentals.startIndex..<romanEnd])
        let romanKey = romanRaw.lowercased()
        let isRoman =
            !romanRaw.isEmpty && romans[romanKey] != nil
            && (romanRaw == romanRaw.uppercased() || romanRaw == romanRaw.lowercased())
        let root: Int
        var quality: Quality
        var suffix: String
        var inversion: Int?
        if isRoman {
            let degree = romans[romanKey]!
            root = mod12(key.tonic + key.scale[degree - 1] + accidental)
            quality = romanRaw == romanRaw.lowercased() ? .minor : .major
            suffix = String(afterAccidentals[romanEnd...]).trimmingCharacters(in: .whitespaces)
            // Figured bass on roman numerals: 6, 64, 65, 43, 42, 2.
            let figures: [(String, Int)] = [("64", 2), ("65", 1), ("43", 2), ("42", 3), ("6", 1), ("2", 3)]
            let lowerSuffix = suffix.lowercased()
            for (figure, inv) in figures where lowerSuffix.hasSuffix(figure) {
                let prefix = String(suffix.dropLast(figure.count))
                if prefix.lowercased().hasSuffix("add") { break }
                inversion = inv
                suffix = prefix
                break
            }
        } else {
            guard let first = afterAccidentals.first,
                let letter = letterPitch[Character(first.uppercased())]
            else { throw ModelError.invalid("Unrecognized chord '\(original)'. Use a roman numeral or note name.") }
            var noteCursor = afterAccidentals.index(after: afterAccidentals.startIndex)
            var noteAccidental = 0
            while noteCursor < afterAccidentals.endIndex {
                let c = afterAccidentals[noteCursor]
                if c == "#" || c == "♯" {
                    noteAccidental += 1
                } else if c == "b" || c == "♭" {
                    noteAccidental -= 1
                } else {
                    break
                }
                noteCursor = afterAccidentals.index(after: noteCursor)
            }
            root = mod12(letter + accidental + noteAccidental)
            quality = .major
            suffix = String(afterAccidentals[noteCursor...])
        }

        var omitThird = false
        var omitFifth = false
        var alteredFifth: Int?
        var extras: [Int] = []  // absolute semitones above root
        var seventh: Int?
        // Normalize comma-separated parenthetical modifiers into tokens.
        var extensionTokens: [String] = []
        for modifier in modifiers {
            extensionTokens += modifier.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        }
        // Parse quality and extensions from the suffix, then parenthetical tokens.
        var head = suffix
        func consumeExact(_ token: String) -> Bool {
            guard head.hasPrefix(token) else { return false }
            head.removeFirst(token.count)
            return true
        }
        // Combined/quality prefixes first; case distinguishes m (minor) from M (major).
        if consumeExact("m7b5") || consumeExact("min7b5") || consumeExact("ø7") || consumeExact("ø") {
            quality = .diminished
            extras.append(10)
            seventh = 10
        } else if consumeExact("dim7") || consumeExact("o7") || consumeExact("°7") {
            quality = .diminished
            extras.append(9)
            seventh = 9
        } else if consumeExact("dim") || consumeExact("o") || consumeExact("°") {
            quality = .diminished
        } else if consumeExact("aug") || consumeExact("+") {
            quality = .augmented
        } else if consumeExact("sus4") || consumeExact("sus") {
            quality = .sus4
        } else if consumeExact("sus2") {
            quality = .sus2
        } else if consumeExact("maj7") || consumeExact("Maj7") || consumeExact("M7") {
            extras.append(11)
            seventh = 11
        } else if consumeExact("maj9") || consumeExact("Maj9") || consumeExact("M9") {
            extras.append(11)
            extras.append(14)
            seventh = 11
        } else if consumeExact("min7") || consumeExact("m7") {
            quality = .minor
            extras.append(10)
            seventh = 10
        } else if consumeExact("min9") || consumeExact("m9") {
            quality = .minor
            extras.append(10)
            extras.append(14)
            seventh = 10
        } else if consumeExact("maj") || consumeExact("Maj") || consumeExact("M") {
            quality = .major
        } else if consumeExact("min") || consumeExact("m") {
            quality = .minor
        }
        // Remaining chained extensions may appear in any order.
        var guardCount = 0
        while !head.isEmpty, guardCount < 8 {
            guardCount += 1
            let lower = head.lowercased()
            if lower.hasPrefix("add9") || lower.hasPrefix("add2") {
                head.removeFirst(4)
                extras.append(14)
            } else if lower.hasPrefix("add11") || lower.hasPrefix("add4") {
                head.removeFirst(lower.hasPrefix("add11") ? 5 : 4)
                extras.append(17)
            } else if lower.hasPrefix("add13") || lower.hasPrefix("add6") {
                head.removeFirst(5)
                extras.append(21)
            } else if lower.hasPrefix("omit5") || lower.hasPrefix("no5") {
                head.removeFirst(lower.hasPrefix("omit5") ? 5 : 3)
                omitFifth = true
            } else if lower.hasPrefix("omit3") || lower.hasPrefix("no3") {
                head.removeFirst(lower.hasPrefix("omit3") ? 5 : 3)
                omitThird = true
            } else if lower.hasPrefix("sus4") {
                head.removeFirst(4)
                quality = .sus4
            } else if lower.hasPrefix("sus2") {
                head.removeFirst(4)
                quality = .sus2
            } else if lower.hasPrefix("b5") || lower.hasPrefix("♭5") {
                head.removeFirst(2)
                alteredFifth = 6
            } else if lower.hasPrefix("#5") || lower.hasPrefix("♯5") {
                head.removeFirst(2)
                alteredFifth = 8
            } else if lower.hasPrefix("b9") || lower.hasPrefix("♭9") {
                head.removeFirst(2)
                extras.append(13)
            } else if lower.hasPrefix("#9") || lower.hasPrefix("♯9") {
                head.removeFirst(2)
                extras.append(15)
            } else if lower.hasPrefix("#11") {
                head.removeFirst(3)
                extras.append(18)
            } else if lower.hasPrefix("b13") || lower.hasPrefix("♭13") {
                head.removeFirst(3)
                extras.append(20)
            } else if lower.hasPrefix("maj7") {
                head.removeFirst(4)
                extras.append(11)
                seventh = 11
            } else if lower.hasPrefix("m7b5") {
                head.removeFirst(4)
                quality = .diminished
                extras.append(10)
                seventh = 10
            } else if lower.hasPrefix("dim7") {
                head.removeFirst(4)
                quality = .diminished
                extras.append(9)
                seventh = 9
            } else if lower.hasPrefix("min7") {
                head.removeFirst(4)
                quality = .minor
                extras.append(10)
                seventh = 10
            } else if lower.hasPrefix("m") {
                head.removeFirst()
                quality = .minor
            } else if lower.hasPrefix("7") {
                head.removeFirst()
                extras.append(10)
                seventh = 10
            } else if lower.hasPrefix("9") {
                head.removeFirst()
                extras.append(10)
                extras.append(14)
                seventh = 10
            } else if lower.hasPrefix("11") {
                head.removeFirst(2)
                extras.append(10)
                extras.append(14)
                extras.append(17)
                seventh = 10
            } else if lower.hasPrefix("13") {
                head.removeFirst(2)
                extras.append(10)
                extras.append(14)
                extras.append(17)
                extras.append(21)
                seventh = 10
            } else if lower.hasPrefix("6") {
                head.removeFirst()
                extras.append(9)
            } else {
                throw ModelError.invalid("Unrecognized chord extension in '\(original)'.")
            }
        }
        guard head.isEmpty else { throw ModelError.invalid("Unrecognized chord extension in '\(original)'.") }
        for piece in extensionTokens {
            let lower = piece.lowercased()
            if lower.hasPrefix("add9") || lower.hasPrefix("add2") {
                extras.append(14)
            } else if lower.hasPrefix("add11") || lower.hasPrefix("add4") {
                extras.append(17)
            } else if lower.hasPrefix("add13") || lower.hasPrefix("add6") {
                extras.append(21)
            } else if lower.hasPrefix("omit3") || lower.hasPrefix("no3") {
                omitThird = true
            } else if lower.hasPrefix("omit5") || lower.hasPrefix("no5") {
                omitFifth = true
            } else if lower == "9" {
                extras.append(14)
            } else if lower == "maj7" {
                extras.append(11)
                seventh = 11
            } else if lower == "7" {
                extras.append(10)
                seventh = 10
            } else if lower == "sus4" {
                quality = .sus4
            } else if lower == "sus2" {
                quality = .sus2
            } else if !lower.isEmpty {
                throw ModelError.invalid("Unrecognized chord modifier '(\(piece))' in '\(original)'.")
            }
        }

        // Build chord tones.
        var core = quality.intervals
        let thirdPC: Int? = core.count > 1 ? mod12(root + core[1]) : nil
        if omitThird, core.count > 1 { core.remove(at: 1) }
        if let alteredFifth, core.count > 2 { core[2] = alteredFifth }
        let fifthPC: Int? = core.count > 2 ? mod12(root + core[2]) : nil
        if omitFifth {
            if let inversion, inversion == 2 {
                throw ModelError.invalid("Chord '\(original)' omits its fifth but asks for a second inversion.")
            }
            if core.count > 2 { core.removeLast() }
        }
        var intervals = core
        for extra in extras where !intervals.contains(extra) { intervals.append(extra) }
        intervals.sort()
        // Deduplicate by pitch class, keeping the lowest occurrence.
        var seen = Set<Int>()
        var tones: [Int] = []
        for semitone in intervals {
            let pc = mod12(root + semitone)
            if seen.insert(pc).inserted { tones.append(pc) }
        }
        // Determine bass pitch class from inversion or slash bass.
        var bass = mod12(root + (core.first ?? 0))
        if let inversion {
            switch inversion {
            case 1:
                guard core.count > 1 else {
                    throw ModelError.invalid("Chord '\(original)' has no third for its first inversion.")
                }
                bass = mod12(root + core[1])
            case 2:
                guard core.count > 2 else {
                    throw ModelError.invalid("Chord '\(original)' has no fifth for its second inversion.")
                }
                bass = mod12(root + core[2])
            case 3:
                guard let seventh else {
                    throw ModelError.invalid("Chord '\(original)' has no seventh for its third inversion.")
                }
                bass = mod12(root + seventh)
            default: break
            }
        }
        if let slashBass { bass = slashBass }
        if !tones.contains(bass) {
            // A borrowed slash bass (C/D) becomes a required chord tone.
            tones.insert(bass, at: 0)
        }
        var priority: [Int] = []
        func add(_ pc: Int?) {
            guard let pc, !priority.contains(pc) else { return }
            priority.append(pc)
        }
        add(bass)
        add(root)
        add(thirdPC)
        if let seventh { add(mod12(root + seventh)) }
        add(fifthPC)
        for tone in tones { add(tone) }
        return Chord(symbol: original, root: root, bass: bass, tones: tones, priority: priority)
    }

    // MARK: - Bounded dynamic-programming voice leading

    private struct Candidate {
        var notes: [Int]
        var cost: Double
    }

    private static func pitchClass(_ midi: Int) -> Int { mod12(midi) }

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

    private static func combinations(_ list: [Int], choose: Int) -> [[Int]] {
        guard choose > 0 else { return [[]] }
        guard list.count >= choose else { return [] }
        var out: [[Int]] = []
        var current: [Int] = []
        func walk(_ start: Int) {
            if current.count == choose {
                out.append(current)
                return
            }
            let remaining = choose - current.count
            var i = start
            while i <= list.count - remaining {
                current.append(list[i])
                walk(i + 1)
                current.removeLast()
                i += 1
            }
        }
        walk(0)
        return out
    }

    private static func candidates(
        for chord: Chord, voices: Int, low: Int, high: Int, style: Voicing
    ) throws -> [Candidate] {
        let required = Array(chord.priority.prefix(min(voices, chord.priority.count)))
        let chordPCs = Set(chord.tones)
        let bassNotes = (low...high).filter { pitchClass($0) == chord.bass }
        let allowedUpper = (low...high).filter { chordPCs.contains(pitchClass($0)) }
        var result: [Candidate] = []
        let center = Double(low + high) / 2
        for bass in bassNotes {
            let upper = allowedUpper.filter { $0 > bass }
            guard upper.count >= voices - 1 else { continue }
            for combo in combinations(upper, choose: voices - 1) {
                let notes = [bass] + combo
                let present = Set(notes.map(pitchClass))
                guard required.allSatisfy({ present.contains($0) }) else { continue }
                result.append(Candidate(notes: notes, cost: staticCost(notes, style: style, center: center)))
            }
        }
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
        guard (2...6).contains(voices) else {
            throw ModelError.invalid("Voice leading needs 2…6 voices (received \(voices)).")
        }
        guard !chords.isEmpty, chords.count == beats.count else {
            throw ModelError.invalid("Harmony needs one beat length per chord.")
        }
        guard beats.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw ModelError.invalid("Harmony beats must be positive.")
        }
        let low = Int(ceil(range.lowerBound)), high = Int(floor(range.upperBound))
        guard low < high, high - low <= 60 else {
            throw ModelError.invalid("Voice-leading range must be a MIDI span of 1…60 semitones.")
        }
        let parsed = try chords.map { try parseChord($0, in: key) }
        let pools = try parsed.map { try candidates(for: $0, voices: voices, low: low, high: high, style: voicing) }
        var totalCost = [[Double]](repeating: [], count: parsed.count)
        var parent = [[Int]](repeating: [], count: parsed.count)
        totalCost[0] = pools[0].map(\.cost)
        parent[0] = [Int](repeating: -1, count: pools[0].count)
        func transition(_ previous: Candidate, _ current: Candidate) -> Double? {
            var cost = 0.0
            var ties = 0
            for lane in 0..<voices {
                let delta = abs(current.notes[lane] - previous.notes[lane])
                if let maxLeap, Double(delta) > maxLeap + 1e-9 { return nil }
                cost += Double(delta)
                if delta > 5 { cost += Double(delta - 5) * 2 }
                if delta == 0 { ties += 1 }
            }
            if commonTones == .tie { cost -= Double(ties) * 2 }
            return cost + current.cost
        }
        if parsed.count > 1 {
            for c in 1..<parsed.count {
                totalCost[c] = [Double](repeating: .infinity, count: pools[c].count)
                parent[c] = [Int](repeating: -1, count: pools[c].count)
                for j in pools[c].indices {
                    var best = Double.infinity
                    var bestPrev = -1
                    for i in pools[c - 1].indices {
                        guard let step = transition(pools[c - 1][i], pools[c][j]) else { continue }
                        let total = totalCost[c - 1][i] + step
                        if total < best - 1e-9 {
                            best = total
                            bestPrev = i
                        }
                    }
                    totalCost[c][j] = best
                    parent[c][j] = bestPrev
                }
            }
        }
        let last = parsed.count - 1
        guard let finalIndex = totalCost[last].indices.min(by: { totalCost[last][$0] < totalCost[last][$1] }),
            totalCost[last][finalIndex].isFinite
        else {
            throw ModelError.invalid("No legal voice-leading path satisfies range and maxLeap constraints.")
        }
        var path = [Int](repeating: 0, count: parsed.count)
        path[last] = finalIndex
        if parsed.count > 1 {
            for c in stride(from: last, through: 1, by: -1) {
                path[c - 1] = parent[c][path[c]]
            }
        }
        var out: [VoicedChord] = []
        var cursor = 0.0
        for (index, chord) in parsed.enumerated() {
            let notes = pools[index][path[index]].notes
            out.append(
                VoicedChord(
                    symbol: chord.symbol, startBeat: cursor, beats: beats[index], notes: notes, bass: notes[0]))
            cursor += beats[index]
        }
        return out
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
        guard !voicings.isEmpty else { return [] }
        var out: [LaneNote] = []
        for chord in voicings {
            let pitch = chord.top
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

    public static func bassLine(_ voicings: [VoicedChord], tieCommonTones: Bool = true) -> [LaneNote] {
        guard !voicings.isEmpty else { return [] }
        var out: [LaneNote] = []
        for chord in voicings {
            let pitch = chord.bass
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
