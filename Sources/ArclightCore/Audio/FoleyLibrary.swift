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

    struct LocalTermRule: Sendable {
        var term: String
        var context: Set<String>
    }

    /// Keyword senses that mislead natural-language searches in the bundled library.
    /// A term is ignored for its recording unless the query supplies contextual
    /// words; an exact recording id bypasses ranking entirely.
    static let localTermRules: [String: [LocalTermRule]] = [
        "foley-wind": [
            LocalTermRule(
                term: "wind",
                context: [
                    "camera", "film", "advance", "ratchet", "winding", "latch", "gear", "wheel", "click", "dial",
                    "shutter", "photo", "mechanism", "mechanical",
                ])
        ],
        "foley-stream": [
            LocalTermRule(
                term: "stream",
                context: ["pour", "pouring", "liquid", "bottle", "glug", "glugging", "splash", "spout"])
        ],
        "foley-sift": [
            LocalTermRule(
                term: "stream",
                context: [
                    "sand", "dry", "grain", "granular", "powder", "dust", "sift", "grit", "particle", "pour",
                    "pouring",
                ])
        ],
        "foley-glug": [
            LocalTermRule(
                term: "stream",
                context: ["pour", "pouring", "liquid", "bottle", "glug", "glugging", "glass"])
        ],
        "foley-fizz": [
            LocalTermRule(
                term: "air", context: ["jelly", "foam", "bubble", "fizz", "crackle"])
        ],
    ]

    /// Equal scores retain catalog order. A nil score excludes the entry,
    /// while online results may keep a zero score behind stronger matches.
    private static func ranked<T>(_ entries: [T], by score: (T) -> Int?) -> [T] {
        let matches = entries.indices.compactMap { index in
            score(entries[index]).map { (index: index, score: $0) }
        }
        return matches.sorted { a, b in
            a.score == b.score ? a.index < b.index : a.score > b.score
        }.map { entries[$0.index] }
    }

    struct SearchIndex: Sendable {
        private struct Entry: Sendable {
            let item: Item
            let title: Set<String>
            let searchable: Set<String>

            init(_ item: Item) {
                self.item = item
                title = words(item.title)
                searchable = title.union(words(item.tags.joined(separator: " ")))
            }

            func score(_ terms: Set<String>, requireAll: Bool) -> Int? {
                var searchable = searchable
                var effectiveTitle = title
                for rule in localTermRules[item.id] ?? [] where terms.isDisjoint(with: rule.context) {
                    searchable.remove(rule.term)
                    effectiveTitle.remove(rule.term)
                }
                let matches = terms.intersection(searchable).count
                guard !requireAll || matches == terms.count else { return nil }
                return matches * 3 + terms.intersection(effectiveTitle).count
            }
        }

        private let entries: [Entry]

        init(_ items: [Item]) { entries = items.map(Entry.init) }

        func matches(_ query: String, requireAll: Bool, fits: (Item) -> Bool = { _ in true }) -> [Item] {
            let terms = words(query)
            guard !terms.isEmpty else {
                return query.isEmpty || !requireAll ? entries.map(\.item).filter(fits) : []
            }
            return ranked(entries) { entry in
                fits(entry.item) ? entry.score(terms, requireAll: requireAll) : nil
            }.map(\.item)
        }
    }

    static let recordingIndex = SearchIndex(localItems)
    static let musicIndex = SearchIndex(Music.allCases.map(musicItem))
    private static let localByID = Dictionary(
        localItems.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })

    /// Offer actual bundled take IDs on a failed audition. Never substitute a
    /// recording or contact an online provider on the caller's behalf.
    public static func suggestedTakes(for query: String) -> [String] {
        let term = String(query.prefix(96)).replacingOccurrences(of: "motion-", with: "")
        guard !words(term).isEmpty else { return [] }
        return recordingIndex.matches(term, requireAll: true).prefix(4).map(\.id)
    }

    static func explicitLocalItem(_ query: String) -> Item? {
        let id = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !id.isEmpty else { return nil }
        return localByID[id]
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

    public struct SoundProxy: Equatable, Sendable {
        public var id: String
        public var note: String
    }

    /// A truthful, curated answer to a gap query. Proxies are labelled as approximations, never as matches.
    public struct SoundProxyGroup: Equatable, Sendable {
        public var terms: [String]
        public var summary: String
        public var proxies: [SoundProxy]
        public var offlineHint: String?
    }

    private static let proxyIndex = soundProxyGroups.map { group in
        (group: group, terms: Set(group.terms.flatMap(words)))
    }

    /// Gap-query helper: returns the curated proxy groups whose terms appear in the query.
    public static func proxyGroups(for query: String) -> [SoundProxyGroup] {
        var terms = words(query)
        // A named material gives the squeak its meaning. Keep the generic chalk fallback for bare searches.
        if !terms.isDisjoint(with: ["rubber", "elastic", "boing", "rebound", "hinge", "pivot", "joint"]) {
            terms.subtract(["squeak", "squeal"])
        }
        guard !terms.isEmpty else { return [] }
        return ranked(proxyIndex) { entry in
            let hits = terms.intersection(entry.terms).count
            return hits > 0 ? hits : nil
        }.map(\.group)
    }

    public static func proxies(for query: String) -> [SoundProxy] {
        proxyGroups(for: query).first?.proxies ?? []
    }
}
