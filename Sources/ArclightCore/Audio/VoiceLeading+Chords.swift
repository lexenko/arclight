import Foundation

extension VoiceLeading {
    private static let letterPitch = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let degrees = ["i": 0, "ii": 1, "iii": 2, "iv": 3, "v": 4, "vi": 5, "vii": 6]
    private static let accidentals: [Character: Int] = ["#": 1, "♯": 1, "b": -1, "♭": -1]

    private static func takeAccidentals(_ text: inout Substring) -> Int {
        var change = 0
        while let c = text.first, let shift = accidentals[c] {
            change += shift
            text.removeFirst()
        }
        return change
    }

    public static func parseKey(_ text: String) throws -> Key {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let base = letterPitch[first.uppercased()] else {
            throw ModelError.invalid("Unknown key '\(text)'. Use e.g. \"D minor\" or \"Bb major\".")
        }
        var remainder = trimmed.dropFirst()
        let tonic = pitchClass(base + takeAccidentals(&remainder))
        let rest = remainder.trimmingCharacters(in: .whitespaces).lowercased()
        let minor: Bool
        if rest.isEmpty || rest.hasPrefix("maj") {
            minor = false
        } else if rest == "m" || rest.hasPrefix("min") || rest == "-" {
            minor = true
        } else {
            throw ModelError.invalid("Unknown key mode '\(text)'. Use major or minor.")
        }
        return Key(name: trimmed, tonic: tonic, minor: minor)
    }

    public static func parse(_ key: String) throws -> Key { try parseKey(key) }

    public static func parseChord(_ symbol: String, in key: Key) throws -> Chord {
        let original = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { throw ModelError.invalid("Empty chord symbol.") }
        var body = original
        let bass = slashBass(in: &body)
        let (base, modifiers) = try separateModifiers(body, original: original)
        var suffix = base[...]
        let (root, minor, inversion) = try chordRoot(&suffix, in: key, original: original)
        let formula = try ChordFormula(minor: minor, suffix: suffix, modifiers: modifiers, original: original)
        return try formula.chord(symbol: original, root: root, inversion: inversion, slashBass: bass)
    }

    private static func slashBass(in body: inout String) -> Int? {
        guard let slash = body.lastIndex(of: "/") else { return nil }
        let bass = body[body.index(after: slash)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = bass.first, let note = letterPitch[first.uppercased()] else { return nil }
        body = body[..<slash].trimmingCharacters(in: .whitespaces)
        return pitchClass(bass.dropFirst().reduce(note) { $0 + (accidentals[$1] ?? 0) })
    }

    private static func separateModifiers(_ body: String, original: String) throws -> (String, [String]) {
        var base = "", inside = ""
        var modifiers: [String] = []
        var depth = 0
        for ch in body {
            if ch == "(" {
                depth += 1
                if depth == 1 { inside = "" } else { inside.append(ch) }
            } else if ch == ")" {
                if depth == 1 {
                    let group = inside.trimmingCharacters(in: .whitespaces).lowercased()
                    modifiers += group.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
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
        return (base, modifiers)
    }

    private static func chordRoot(
        _ suffix: inout Substring, in key: Key, original: String
    ) throws -> (pitch: Int, minor: Bool, inversion: Int?) {
        let change = takeAccidentals(&suffix)
        guard let first = suffix.first else { throw ModelError.invalid("Unrecognized chord '\(original)'.") }
        let roman = suffix.prefix(while: { "IViv".contains($0) })
        if let degree = degrees[roman.lowercased()], roman == roman.lowercased() || roman == roman.uppercased() {
            let root = pitchClass(key.tonic + key.scale[degree] + change)
            suffix = suffix.dropFirst(roman.count).trimmingCharacters(in: .whitespaces)[...]
            return (root, roman == roman.lowercased(), takeInversion(&suffix))
        }
        guard let letter = letterPitch[first.uppercased()] else {
            throw ModelError.invalid("Unrecognized chord '\(original)'. Use a roman numeral or note name.")
        }
        suffix.removeFirst()
        return (pitchClass(letter + change + takeAccidentals(&suffix)), false, nil)
    }

    // A trailing 6 on a roman numeral means first inversion. On a letter chord it adds a sixth.
    private static func takeInversion(_ suffix: inout Substring) -> Int? {
        let figures = [("64", 2), ("65", 1), ("43", 2), ("42", 3), ("6", 1), ("2", 3)]
        for (figure, inversion) in figures where suffix.hasSuffix(figure) {
            let prefix = suffix.dropLast(figure.count)
            if prefix.lowercased().hasSuffix("add") { return nil }
            suffix = prefix
            return inversion
        }
        return nil
    }
}
