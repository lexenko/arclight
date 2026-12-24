import ArclightPrompts
import Foundation

extension SoundLibrary {
    static func musicItem(_ track: Music) -> Item {
        let tags: [String], events: String, duration: Double
        switch track {
        case .relay:
            duration = 28
            tags = ["precise", "tech", "digital", "bass", "rhythmic", "playful", "minimal"]
            events = "Short bass calls and responses, dry groove enters at 8.5s, opens up at 21s and resolves at 26s."
        case .fold:
            duration = 32
            tags = ["warm", "curious", "playful", "sparse", "soft", "plucked"]
            events = "Spaced phrases with brushes, fuller bass at 18s, resolves around 29s."
        case .distance:
            duration = 45
            tags = ["dark", "electronic", "suspense", "ambient", "bass", "slow"]
            events = "Low swell, exposed pulse at 12s, opens out at 23s, recedes from 34s."
        case .stride:
            duration = 32
            tags = ["upbeat", "funk", "groove", "guitar", "drums", "bright"]
            events = "Full groove from first beat, break at 16s, return at 23s, fades at 30s."
        }
        return Item(
            id: track.id, title: track.rawValue.capitalized, creator: "Arclight · generated with Sound",
            duration: duration, license: "included", source: "Arclight Music", fileURL: track.asset.absoluteString,
            fileType: "mp3", tags: tags + ["music", "instrumental", "score"], events: events)
    }
}
