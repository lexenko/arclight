import ArclightPrompts
import Foundation

public struct SoundLibrary: Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case sfx
        case music
        case any
    }

    public struct Item: Equatable, Sendable {
        public var id: String
        public var title: String
        public var creator: String?
        public var duration: Double?
        public var license: String
        public var licenseVersion: String?
        public var licenseURL: String?
        public var source: String
        public var landing: String?
        public var fileURL: String
        public var fileType: String?
        public var tags: [String]
        public var attribution: String?
        public var contact: Double? = nil
        public var events: String? = nil

        public var licenseName: String {
            let l = license.lowercased()
            if l == "included" { return "Included recording" }
            if l == "cc0" { return "CC0" }
            if l == "pdm" { return "Public domain" }
            return "CC " + l.uppercased() + (licenseVersion.map { " \($0)" } ?? "")
        }

        public var needsCredit: Bool { !["cc0", "pdm", "included"].contains(license.lowercased()) }

        public var line: String {
            var s = "\(id) — \(title)"
            if let d = duration { s += ", \(Format.number(d.rounded(places: 1)))s" }
            if let contact { s += ", contact +\(Format.number(contact))s" }
            if let c = creator { s += " by \(c)" }
            s += " (\(source), \(licenseName)\(needsCredit ? ", credit needed" : ""))"
            let t = tags.prefix(6)
            if !t.isEmpty { s += " [" + t.joined(separator: ", ") + "]" }
            if let events { s += " — take notes (raw seconds): " + events }
            return s
        }

        public var credit: String {
            if let a = attribution, !a.isEmpty { return a + (landing.map { " (\($0))" } ?? "") }
            return "“\(title)”" + (creator.map { " by \($0)" } ?? "") + ", \(licenseName)"
                + (landing.map { " — \($0)" } ?? "")
        }
    }

    public struct FamilyCount: Equatable, Sendable {
        public var family: String
        public var count: Int
    }

    /// Keep recorded actions ahead of stylized UI gestures when both match the same words.
    public static let localItems: [Item] = Foley.recordings.map(localItem) + MotionRecording.allCases.map(motionItem)

    static let localFamilies: [(name: String, ids: Set<String>)] = [
        ("motion gestures", Set(MotionRecording.allCases.map(\.id))),
        (
            "footsteps",
            ["foley-sole-1", "foley-sole-2", "foley-sole-3", "foley-sole-4", "foley-stride", "foley-paving"]
        ),
        ("paper & writing", ["foley-leaf", "foley-paper", "foley-pencil", "foley-sift"]),
        (
            "fabric & leather",
            [
                "foley-jacket", "foley-cloth", "foley-veil", "foley-brush", "foley-strain", "foley-glide",
                "foley-crumble",
            ]
        ),
        (
            "mechanism & hardware",
            [
                "foley-catch", "foley-release", "foley-clack", "foley-switch", "foley-shutter", "foley-wind",
                "foley-detent", "foley-cap", "foley-seal",
            ]
        ),
        (
            "wet & viscous",
            [
                "foley-dollop", "foley-lotion", "foley-swirl", "foley-cream", "foley-fold", "foley-squeeze",
                "foley-fizz", "foley-flow", "foley-foam",
            ]
        ),
        ("water", ["foley-drop", "foley-bead", "foley-stream", "foley-glug"]),
        ("impacts", ["foley-cover", "foley-sheet", "foley-glass", "foley-puff", "foley-pad"]),
        ("resonance & designed motion", ["foley-tension", "foley-resolve"]),
        ("air", ["foley-air"]),
        ("stone & grit", ["foley-stone"]),
        (
            "ambience",
            ["foley-room", "foley-rain", "foley-idle", "foley-surf", "foley-trees", "foley-rail"]
        ),
    ]

    public static func family(of id: String) -> String? {
        localFamilies.first { $0.ids.contains(id) }?.name
    }

    public static func familyCounts(_ items: [Item]) -> [FamilyCount] {
        var counts: [String: Int] = [:]
        for item in items {
            guard let family = family(of: item.id) else { continue }
            counts[family, default: 0] += 1
        }
        return localFamilies.compactMap { name, _ in
            counts[name].map { FamilyCount(family: name, count: $0) }
        }
    }

    public struct GestureBank: Equatable, Sendable {
        public var id: String
        public var title: String
        public var usage: String
        public var aliases: [String]
    }

    /// Bundled gesture banks edited by sound_fit. Kept outside sound_search's 59-item local list.
    public static let gestureBanks: [GestureBank] = [
        GestureBank(
            id: "keys",
            title: "typing: eight 100 ms key down/up edits from four presses (0.80 s bank, up to 512 contacts)",
            usage: "sound_fit {gesture:\"keys\", scene, node|cursor|times} or audio_listen {take:\"keys\"}",
            aliases: ["keys", "key", "typing", "type", "typed", "keystroke", "keystrokes", "keyboard"]),
        GestureBank(
            id: "trace",
            title: "continuous fine friction stroke: looped 150 ms overlap bank (2.50 s, edits 0.1–15 s)",
            usage: "sound_fit {gesture:\"trace\", scene, at, duration} or audio_listen {take:\"trace\"}",
            aliases: ["trace", "tracing"]),
    ]

    static let contactHint =
        "For repeated contact try sound_phrase voices landing (padded), knock (wood) or latch (switch). Use [time, 0, peak dBFS] and vary force while the recordings stay at native pitch."
    static let instrumentHint =
        "For sound_phrase try upright (piano, MIDI 35–87) or arco (bowed cellos, 34–55). Favor lower notes for an exposed bow and use the upper range in a soft blend. Peak dBFS sets touch unless you specify effort 0–1."
    private static let bankHint =
        "Gesture banks use sound_fit or audio_listen take. Try keys for typed key down/up edits or trace for fine friction. Import motion-* for stylized UI gestures."
    public static let gestureHintText = [contactHint, instrumentHint, bankHint].joined(separator: "\n")

    public static func gestureBankMatches(for query: String) -> [GestureBank] {
        let terms = words(query)
        guard !terms.isEmpty else { return [] }
        return gestureBanks.filter { !terms.isDisjoint(with: $0.aliases) }
    }

    public static func gestureHint(for query: String, items: [Item]) -> String? {
        let terms = words(query)
        let gestureTerms: Set<String> = [
            "motion", "gesture", "ui", "typing", "type", "keys", "key", "trace", "tracing", "signal", "digital",
            "interface", "friction",
        ]
        var hints: [String] = []
        if !terms.isDisjoint(with: [
            "thud", "hit", "impact", "tap", "knock", "landing", "switch", "latch", "contact",
        ]) {
            hints.append(contactHint)
        }
        if !terms.isDisjoint(with: [
            "instrument", "music", "score", "piano", "upright", "cello", "arco", "marimba",
            "string",
        ]) {
            hints.append(instrumentHint)
        }
        if !terms.isDisjoint(with: ["drag", "slide", "sliding", "friction", "scrape"]) {
            hints.append(
                "For continuous dry friction of a specific length, compare the synthesized sound_synth preset drag with foley-glide."
            )
        }
        if !terms.isDisjoint(with: ["distance", "distant", "far", "near"]) {
            hints.append(
                "For perspective use space \"distance\" with reverb from 0 (close) to 1 (far). The direct sound stays on its frame."
            )
        }
        if !terms.isDisjoint(with: gestureTerms) || items.contains(where: { $0.id.hasPrefix("motion-") }) {
            hints.append(bankHint)
        }
        return hints.isEmpty ? nil : hints.joined(separator: "\n")
    }

    let session: URLSession
    let api: URL
    public init(session: URLSession = .shared, api: URL = URL(string: "https://api.openverse.org/v1")!) {
        self.session = session; self.api = api
    }

    public func search(
        _ query: String, kind: Kind = .any, limit: Int? = nil, minSeconds: Double? = nil, maxSeconds: Double? = nil,
        commercial: Bool = true, source: Source = .auto
    ) async throws -> [Item] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = limit ?? (term.isEmpty ? 100 : 8)
        guard limit > 0 else { return [] }
        func fits(_ item: Item) -> Bool {
            guard let d = item.duration else { return true }
            return d >= (minSeconds ?? 0) && d <= (maxSeconds ?? .infinity)
        }
        if source != .online, kind != .music, let exact = Self.explicitLocalItem(term), fits(exact) {
            return [exact]
        }
        if source != .online, kind == .music || (kind == .any && Self.words(term).contains("music")) {
            let matches = Self.ranked(Music.allCases.map(Self.musicItem).filter(fits), query: term, requireAll: true)
            if !matches.isEmpty { return Array(matches.prefix(limit)) }
        }
        if source != .online, kind != .music {
            let local = Self.ranked(Self.localItems.filter(fits), query: term, requireAll: true)
            if !local.isEmpty { return Array(local.prefix(limit)) }
        }
        guard source != .local, !term.isEmpty else { return [] }
        var c = URLComponents(url: api.appendingPathComponent("audio/"), resolvingAgainstBaseURL: false)!
        var q = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "page_size", value: "20")]
        if commercial { q.append(URLQueryItem(name: "license_type", value: "commercial,modification")) }
        switch kind {
        case .sfx: q.append(URLQueryItem(name: "source", value: "freesound"))
        case .music: q.append(URLQueryItem(name: "category", value: "music"))
        case .any: break
        }
        c.queryItems = q
        let v = try await json(c.url!)
        guard let results = v["results"]?.array else { throw ImageAIError.failed("sound search: unexpected answer") }
        var out: [Item] = []
        for r in results {
            guard let item = Self.item(r) else { continue }
            if commercial && !["cc0", "pdm", "by", "by-sa"].contains(item.license.lowercased()) { continue }
            if fits(item), !item.id.hasPrefix("foley-"), !item.id.hasPrefix("music-"), !item.id.hasPrefix("motion-") {
                out.append(item)
            }
        }
        return Array(Self.ranked(out, query: term, requireAll: false).prefix(limit))
    }

    static func item(_ r: JSONValue) -> Item? {
        guard let id = r["id"]?.string else { return nil }
        func playable(_ type: String?) -> Bool {
            guard let t = type?.lowercased() else { return true }
            return AudioFiles.readable.contains(t) || t == "mp32"
        }
        var file = r["url"]?.string
        var type = r["filetype"]?.string
        if !playable(type) {
            let alt = r["alt_files"]?.array?.first { playable($0["filetype"]?.string) && $0["url"]?.string != nil }
            file = alt?["url"]?.string
            type = alt?["filetype"]?.string
        }
        guard let file, file.hasPrefix("https://") || file.hasPrefix("http://") else { return nil }
        return Item(
            id: id, title: r["title"]?.string ?? id, creator: r["creator"]?.string,
            duration: r["duration"]?.double.map { $0 / 1000 }, license: r["license"]?.string ?? "unknown",
            licenseVersion: r["license_version"]?.string, licenseURL: r["license_url"]?.string,
            source: r["source"]?.string ?? r["provider"]?.string ?? "openverse",
            landing: r["foreign_landing_url"]?.string, fileURL: file, fileType: type,
            tags: r["tags"]?.array?.compactMap { $0["name"]?.string } ?? [],
            attribution: r["attribution"]?.string)
    }

    public func get(_ id: String) async throws -> Item {
        if id.hasPrefix("motion-") {
            guard let take = MotionRecording.find(id) else { throw ImageAIError.failed("Unknown motion recording") }
            return Self.motionItem(take)
        }
        if id.hasPrefix("music-") {
            guard let track = Music.find(id) else { throw ImageAIError.failed("Unknown bundled music") }
            return Self.musicItem(track)
        }
        if id.hasPrefix("foley-") { return Self.localItem(try Self.recording(id)) }
        let v = try await json(
            api.appendingPathComponent("audio").appendingPathComponent(id).appendingPathComponent(""))
        guard let item = Self.item(v) else { throw ImageAIError.failed("sound '\(id)' has no file Arclight can play") }
        return item
    }

    public func importSound(
        _ id: String, name: String? = nil, store: ProjectStore
    ) async throws -> (
        item: Item, asset: String
    ) {
        let item = try await get(id)
        if id.hasPrefix("foley-") || Music.find(id) != nil || MotionRecording.find(id) != nil {
            let url = try Music.find(id)?.asset ?? MotionRecording.find(id)?.asset ?? Self.recording(id).asset
            let asset = try AudioFiles.write(
                Data(contentsOf: url), base: AudioFiles.slug(name ?? id), store: store)
            AudioFiles.credit(store, asset: asset, line: item.credit)
            return (item, asset)
        }
        guard let u = URL(string: item.fileURL), u.scheme == "https" || u.scheme == "http" else {
            throw ImageAIError.failed("sound library: bad file URL")
        }
        let data = try await get(u)
        let asset = try AudioFiles.write(data, base: AudioFiles.slug(name ?? item.title), store: store)
        AudioFiles.credit(store, asset: asset, line: item.credit)
        ImageAI.log(
            store, op: "sound", model: "openverse/\(item.source)", prompt: item.title, source: item.landing,
            asset: asset)
        return (item, asset)
    }

    public func measure(_ item: Item) async throws -> AudioDescriptors {
        if let take = MotionRecording.find(item.id) { return try AudioDescriptors.measure(take.asset) }
        if let track = Music.find(item.id) { return try AudioDescriptors.measure(track.asset) }
        if item.id.hasPrefix("foley-") { return try AudioDescriptors.measure(Self.recording(item.id).asset) }
        guard let u = URL(string: item.fileURL), u.scheme == "https" || u.scheme == "http" else {
            throw ImageAIError.failed("sound library: bad file URL")
        }
        let data = try await get(u)
        guard data.count <= AudioFiles.maxBytes, let ext = AudioFiles.sniff(data) else {
            throw ImageAIError.failed("not a playable sound")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString).\(ext)")
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try AudioDescriptors.measure(tmp)
    }

    func get(_ url: URL) async throws -> Data {
        try await LibraryHTTP.get(url, session: session) { code in
            code == 404
                ? "sound library: not found (check the id with sound_search)"
                : code == 429
                    ? "sound library: online search quota reached. Use sound_search with source local and an empty query for included recordings."
                    : "sound library: HTTP \(code)"
        }
    }

    func json(_ url: URL) async throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: try await get(url))
    }
}
