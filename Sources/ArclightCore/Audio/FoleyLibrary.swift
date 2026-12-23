import ArclightPrompts
import Foundation

extension SoundLibrary {
    public enum Source: String, Sendable { case auto, local, online }

    /// Match whole words only. Short stems account for simple English inflections
    /// without turning "train" into "rain" or "doorbell" into "door".
    static func words(_ text: String) -> Set<String> {
        Set(
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map { part -> String in
                if part.count > 4 && part.hasSuffix("s") && !part.hasSuffix("ss") { return String(part.dropLast()) }
                return String(part)
            }
        ).subtracting(["sound", "sfx", "foley", "effect", "a", "of", "the", "on", "in", "and", "with"])
    }

    static func ranked(_ items: [Item], query: String, requireAll: Bool) -> [Item] {
        let terms = words(query)
        guard !terms.isEmpty else { return query.isEmpty || !requireAll ? items : [] }
        let scored = items.enumerated().compactMap { index, item -> (Int, Int, Item)? in
            let title = words(item.title)
            let matches = terms.intersection(title.union(words(item.tags.joined(separator: " ")))).count
            if requireAll && matches < terms.count { return nil }
            let score = matches * 3 + terms.intersection(title).count
            return (score, index, item)
        }
        return scored.sorted { a, b in a.0 == b.0 ? a.1 < b.1 : a.0 > b.0 }.map { $0.2 }
    }

    static func localItem(_ row: Foley.Recording) -> Item {
        var credit = "“\(row.original)” by \(row.creator), CC0 1.0, excerpt from \(row.start)s"
        if row.derivedFrom != nil, let process = row.processing {
            credit += ". Sound design: " + process
        }
        return Item(
            id: row.id, title: row.description, creator: row.creator, duration: row.duration, license: "cc0",
            licenseVersion: "1.0", licenseURL: "https://creativecommons.org/publicdomain/zero/1.0/",
            source: "Arclight Foley", landing: row.url, fileURL: row.asset.absoluteString, fileType: "wav",
            tags: row.keywords, attribution: credit,
            contact: row.contact, events: row.events)
    }

    static func recording(_ id: String) throws -> Foley.Recording {
        guard let row = Foley.recordings.first(where: { $0.id == id }) else {
            throw ImageAIError.failed("Unknown local recording. Check sound_search with source local.")
        }
        return row
    }
}
