import ArclightPrompts
import Foundation

extension SoundLibrary {
    // Search, sketches and committed performances share the renderer's voice IDs
    // and ranges. A recording's native roots are distinct from its pitch limits.
    private struct Voice {
        let id: String
        let label: String
        let terms: Set<String>

        init(_ id: String, _ range: ClosedRange<Double>? = nil) {
            self.id = id
            let pitches = range.map { " \(Format.number($0.lowerBound))–\(Format.number($0.upperBound))" } ?? ""
            let description = Self.descriptions[id]
            label = id + pitches + (description.map { " (\($0))" } ?? "")
            terms = SoundLibrary.words(id)
        }

        private static let descriptions = [
            "arco": "bowed cellos", "bass": "plucked bass", "breath": "held flute",
            "cello": "held cello", "felt": "felt piano", "horn": "French horn",
            "pizz": "pizzicato cello", "pluck": "plucked violin", "spiccato": "short alternating bows",
            "upright": "upright piano", "violins": "sustained violins",
            "guitar": "clean electric guitar", "synthbass": "filtered synth bass", "lead": "pulse lead",
        ]
    }

    private static let voiceGroups: [(title: String, voices: [Voice])] = {
        let takes = Dictionary(grouping: InstrumentTake.all, by: \.voice)
        var pitched: [Voice] = [], hits: [Voice] = []
        for id in takes.keys.sorted() {
            guard let roots = takes[id]?.map(\.midi), let low = roots.min(), let high = roots.max() else { continue }
            if high > 0 { pitched.append(Voice(id, low...high)) } else { hits.append(Voice(id)) }
        }
        let played = PlayedInstrument.allCases.map { Voice($0.rawValue, $0.pitchRange) }
        let synths = SoundPhrase.SynthVoice.allCases.map { Voice($0.rawValue, $0.pitchRange) }
        return [
            ("Recorded MIDI roots (±24 semitones)", pitched),
            ("Stereo MIDI", played.sorted { $0.id < $1.id }),
            ("Synthesized MIDI", synths.sorted { $0.id < $1.id }),
            ("Percussion (0 is the original pitch)", hits),
        ]
    }()

    package static let instrumentGuide = describeVoices(matching: [])

    /// Resolve a named instrument locally before automatic recording search
    /// goes online. Keep exact recording and gesture matches (e.g. keys).
    package static func editableVoices(for query: String) -> String? {
        let name = query.lowercased()
        if name == "instrument" || name == "instruments" { return instrumentGuide }
        guard
            voiceGroups.contains(where: { $0.voices.contains(where: { $0.id == name }) })
                || ["electric guitar", "synth bass", "synth lead", "pulse lead"].contains(name),
            gestureBankMatches(for: name).isEmpty, recordingIndex.matches(name, requireAll: true).isEmpty
        else { return nil }
        return matchedVoices(for: words(name))
    }

    private static func describeVoices(matching terms: Set<String>) -> String {
        voiceGroups.compactMap { group in
            let matches = group.voices.filter { terms.isEmpty || !terms.isDisjoint(with: $0.terms) }
            guard !matches.isEmpty else { return nil }
            return group.title + ": " + matches.map(\.label).joined(separator: ", ") + "."
        }.joined(separator: "\n")
    }

    static func instrumentHint(for terms: Set<String>) -> String? {
        matchedVoices(for: terms).map { "Editable sound_phrase voices. " + $0 }
    }

    private static func matchedVoices(for terms: Set<String>) -> String? {
        guard !terms.isEmpty else { return nil }
        var search = terms
        if terms.contains("synth") || terms.contains("synthesizer") {
            if terms.contains("bass") {
                search.insert("synthbass")
                search.remove("bass")
            } else if !terms.contains("lead") {
                search.formUnion(SoundPhrase.SynthVoice.allCases.flatMap { words($0.rawValue) })
            }
        }
        if terms.contains("pulse") && terms.contains("lead") { search.remove("pulse") }
        if terms.contains("string") { search.formUnion(["cello", "violin", "bow"]) }
        if search.contains("bow") || search.contains("bowed") { search.formUnion(["arco", "spiccato", "violin"]) }
        if search.contains("cello") { search.formUnion(["arco", "pizz"]) }
        if search.contains("violin") { search.formUnion(["spiccato", "pluck"]) }
        if search.contains("piano") { search.formUnion(["felt", "upright"]) }
        if search.contains("woodwind") { search.formUnion(["bassoon", "flute", "clarinet"]) }
        if search.contains("flute") { search.insert("breath") }
        if terms.contains("brass") { search.insert("horn") }
        if terms.contains("percussion") { search.formUnion(["marimba", "bell", "drum"]) }
        if search.contains("drum") { search.formUnion(["kick", "snare", "shaker", "log"]) }
        let broad = !terms.isDisjoint(with: ["instrument", "music", "score", "orchestra", "orchestral"])
        let result = describeVoices(matching: search)
        guard broad || !result.isEmpty else { return nil }
        return result.isEmpty ? instrumentGuide : result
    }
}
