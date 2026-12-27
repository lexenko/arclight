import ArclightCore
import Foundation

extension StudioLibraryCatalog {
    struct Section {
        let family: String
        var items: [SoundLibrary.Item]
    }

    /// Preserve the catalog's first result for Return-to-preview, even in a
    /// search. Group in order of first appearance and keep unmatched items.
    static func sections(_ items: [SoundLibrary.Item]) -> [Section] {
        var result: [Section] = []
        for item in items {
            let name = SoundLibrary.family(of: item.id) ?? "Other"
            if let index = result.firstIndex(where: { $0.family == name }) {
                result[index].items.append(item)
            } else {
                result.append(Section(family: name, items: [item]))
            }
        }
        return result
    }

    /// The catalog describes each take in a sentence. Use short names for the
    /// narrow browser, keeping the descriptions for search, help and VoiceOver.
    static func displayName(_ item: SoundLibrary.Item) -> String { names[item.id] ?? item.title }

    /// A recorded hit keeps the same name when chosen from the inspector.
    static func voiceName(_ voice: String) -> String {
        names[voice] ?? voice.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private static let names: [String: String] = [
        "guitar": "Electric guitar", "synthbass": "Synth bass", "lead": "Pulse lead",
        "nylon": "Nylon guitar", "steel": "Steel-string guitar", "sax": "Tenor sax",
        "foley-sole-1": "Soft running shoe", "foley-sole-2": "Light sole",
        "foley-sole-3": "Firm footfall", "foley-sole-4": "Padded footfall",
        "foley-stride": "Running steps", "foley-paving": "Steps on paving",
        "foley-catch": "Spring latch", "foley-release": "Metal release",
        "foley-clack": "Wooden clack", "foley-cover": "Book closing",
        "foley-leaf": "Page turn", "foley-paper": "Paper rustle",
        "foley-jacket": "Leather sleeve", "foley-cloth": "Fabric rub",
        "foley-room": "Room hum", "foley-rain": "Rain on the street",
        "foley-idle": "Diesel idle", "foley-switch": "Plastic switch",
        "foley-glass": "Glass tick", "foley-sheet": "Sheet metal crash",
        "foley-shutter": "Camera shutter", "foley-pencil": "Pencil strokes",
        "foley-drop": "Water plop", "foley-surf": "Breaking wave",
        "foley-trees": "Wind in trees", "foley-rail": "Train approaching",
        "foley-air": "Stick whoosh", "foley-strain": "Leather creak",
        "foley-stone": "Stone scrape", "foley-puff": "Soft landing",
        "foley-pad": "Padded tap", "foley-veil": "Fabric unfurling",
        "foley-brush": "Brush on cloth", "foley-dollop": "Lotion dab",
        "foley-lotion": "Sticky taps", "foley-swirl": "Wet scrub",
        "foley-cream": "Spreading lather", "foley-fold": "Sticky pull",
        "foley-squeeze": "Gel squeeze", "foley-fizz": "Jelly fizz",
        "foley-bead": "Drop in a bottle", "foley-stream": "Bubbling stream",
        "foley-cap": "Cap twist", "foley-seal": "Cap clicks",
        "foley-glug": "Liquid pour", "foley-wind": "Film advance",
        "foley-detent": "Double click", "foley-glide": "Textured glide",
        "foley-tension": "Rising metal ring", "foley-resolve": "Low resonance",
        "foley-sift": "Falling grains", "foley-crumble": "Dry crumble",
        "foley-flow": "Thick liquid", "foley-foam": "Soft bubbles",
        "motion-transfer": "Digital handoff", "motion-divide": "Granular split",
        "motion-unfold": "Interface pop", "motion-settle": "Confirmation",
        "motion-pressure": "Muted rebound",
    ]
}
