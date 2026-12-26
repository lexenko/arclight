import Foundation

extension VoiceLeading {
    struct ChordFormula {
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

        private var quality: Quality
        private var omitThird = false
        private var omitFifth = false
        private var alteredFifth: Int?
        private var extras: [Int] = []
        private var seventh: Int?

        private enum Change {
            case quality(Quality)
            case seventh(Int, quality: Quality? = nil, extensions: [Int] = [])
            case add(Int), fifth(Int)
            case omitThird, omitFifth
        }

        private typealias Rule = (names: [String], change: Change)

        // Case matters for the leading quality (m and M differ). More specific spellings come first.
        private static let qualities: [Rule] = [
            (["m7b5", "min7b5", "ø7", "ø"], .seventh(10, quality: .diminished)),
            (["dim7", "o7", "°7"], .seventh(9, quality: .diminished)),
            (["dim", "o", "°"], .quality(.diminished)), (["aug", "+"], .quality(.augmented)),
            (["sus4", "sus"], .quality(.sus4)),
            (["maj7", "Maj7", "M7"], .seventh(11)), (["maj9", "Maj9", "M9"], .seventh(11, extensions: [14])),
            (["min7", "m7"], .seventh(10, quality: .minor)),
            (["min9", "m9"], .seventh(10, quality: .minor, extensions: [14])),
            (["maj", "Maj", "M"], .quality(.major)), (["min", "m"], .quality(.minor)),
        ]
        private static let additions: [Rule] = [
            (["add9", "add2"], .add(14)), (["add11", "add4"], .add(17)), (["add13", "add6"], .add(21)),
            (["omit5", "no5"], .omitFifth), (["omit3", "no3"], .omitThird),
        ]
        private static let extensions: [Rule] =
            additions + [
                (["sus4"], .quality(.sus4)), (["sus2"], .quality(.sus2)),
                (["b5", "♭5"], .fifth(6)), (["#5", "♯5"], .fifth(8)),
                (["b9", "♭9"], .add(13)), (["#9", "♯9"], .add(15)), (["#11"], .add(18)), (["b13", "♭13"], .add(20)),
                (["maj7"], .seventh(11)), (["m7b5"], .seventh(10, quality: .diminished)),
                (["dim7"], .seventh(9, quality: .diminished)), (["min7"], .seventh(10, quality: .minor)),
                (["m"], .quality(.minor)), (["7"], .seventh(10)), (["9"], .seventh(10, extensions: [14])),
                (["11"], .seventh(10, extensions: [14, 17])), (["13"], .seventh(10, extensions: [14, 17, 21])),
                (["6"], .add(9)),
            ]

        init(minor: Bool, suffix: Substring, modifiers: [String], original: String) throws {
            quality = minor ? .minor : .major
            var tail = suffix
            _ = consume(&tail, from: Self.qualities)
            var head = tail.lowercased()[...]
            for _ in 0..<8 {
                guard !head.isEmpty, consume(&head, from: Self.extensions) else { break }
            }
            guard head.isEmpty else { throw ModelError.invalid("Unrecognized chord extension in '\(original)'.") }
            for piece in modifiers {
                var token = piece[...]
                if consume(&token, from: Self.additions) { continue }
                switch piece {
                case "9": extras.append(14)  // Parenthesized 9 does not imply a seventh.
                case "maj7", "7", "sus4", "sus2": _ = consume(&token, from: Self.extensions)
                default: throw ModelError.invalid("Unrecognized chord modifier '(\(piece))' in '\(original)'.")
                }
            }
        }

        private mutating func consume(_ text: inout Substring, from rules: [Rule]) -> Bool {
            for rule in rules {
                guard let token = rule.names.first(where: { text.hasPrefix($0) }) else { continue }
                text.removeFirst(token.count)
                switch rule.change {
                case .quality(let next): quality = next
                case .seventh(let value, let next, let extra):
                    if let next { quality = next }
                    seventh = value
                    extras.append(value)
                    extras += extra
                case .add(let interval): extras.append(interval)
                case .fifth(let interval): alteredFifth = interval
                case .omitThird: omitThird = true
                case .omitFifth: omitFifth = true
                }
                return true
            }
            return false
        }

        func chord(symbol original: String, root: Int, inversion: Int?, slashBass: Int?) throws -> Chord {
            var core = quality.intervals
            let thirdPC: Int? = core.count > 1 ? pitchClass(root + core[1]) : nil
            if omitThird, core.count > 1 { core.remove(at: 1) }
            if let alteredFifth, core.count > 2 { core[2] = alteredFifth }
            let fifthPC: Int? = core.count > 2 ? pitchClass(root + core[2]) : nil
            if omitFifth {
                if let inversion, inversion == 2 {
                    throw ModelError.invalid("Chord '\(original)' omits its fifth but asks for a second inversion.")
                }
                if core.count > 2 { core.removeLast() }
            }
            // Deduplicate by pitch class, keeping the lowest occurrence.
            var seen = Set<Int>()
            var tones = (core + extras).sorted().map { pitchClass(root + $0) }.filter { seen.insert($0).inserted }
            // Determine bass pitch class from inversion or slash bass.
            var bass = root
            if let inversion {
                switch inversion {
                case 1:
                    guard core.count > 1 else {
                        throw ModelError.invalid("Chord '\(original)' has no third for its first inversion.")
                    }
                    bass = pitchClass(root + core[1])
                case 2:
                    guard core.count > 2 else {
                        throw ModelError.invalid("Chord '\(original)' has no fifth for its second inversion.")
                    }
                    bass = pitchClass(root + core[2])
                case 3:
                    guard let seventh else {
                        throw ModelError.invalid("Chord '\(original)' has no seventh for its third inversion.")
                    }
                    bass = pitchClass(root + seventh)
                default: break
                }
            }
            if let slashBass { bass = slashBass }
            if !tones.contains(bass) {
                // A borrowed slash bass (C/D) becomes a required chord tone.
                tones.insert(bass, at: 0)
            }
            let preferences: [Int?] = [bass, root, thirdPC, seventh.map { pitchClass(root + $0) }, fifthPC]
            seen.removeAll()
            let priority = (preferences.compactMap { $0 } + tones).filter { seen.insert($0).inserted }
            return Chord(symbol: original, root: root, bass: bass, tones: tones, priority: priority)
        }
    }
}
