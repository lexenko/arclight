import Foundation

/// Optional dramatic intent attached to a review (`review_cut`, `mix_check`): which music was
/// promised, where it must carry the scene, where it must withhold, and what stays foreground.
public struct SoundArc: Equatable, Sendable {
    public enum Quiet: String, Sendable {
        case all, music
    }

    public struct Required: Equatable, Sendable {
        public var role: String
        public var from: Double
        public var to: Double
        public var minActive: Double

        public init(role: String = "music", from: Double, to: Double, minActive: Double = 0.6) {
            self.role = role
            self.from = from
            self.to = to
            self.minActive = minActive
        }
    }

    public struct Turn: Equatable, Sendable {
        public var marker: String?
        public var from: Double
        public var to: Double
        public var quiet: Quiet
        public var depthDB: Double

        public init(
            marker: String? = nil, from: Double, to: Double, quiet: Quiet = .all, depthDB: Double = 24
        ) {
            self.marker = marker
            self.from = from
            self.to = to
            self.quiet = quiet
            self.depthDB = depthDB
        }
    }

    public struct Foreground: Equatable, Sendable {
        public var id: String
        public var from: Double
        public var to: Double

        public init(id: String, from: Double, to: Double) {
            self.id = id
            self.from = from
            self.to = to
        }
    }

    public struct Motif: Equatable, Sendable {
        public var id: String
        public var parts: [String]

        public init(id: String, parts: [String]) {
            self.id = id
            self.parts = parts
        }
    }

    /// "score" promises music (an implicit music requirement if none is listed), "none" opts out.
    public var music: String?
    public var required: [Required]
    public var turns: [Turn]
    public var foreground: [Foreground]
    public var motifs: [Motif]

    public init(
        music: String? = nil, required: [Required] = [], turns: [Turn] = [], foreground: [Foreground] = [],
        motifs: [Motif] = []
    ) {
        self.music = music
        self.required = required
        self.turns = turns
        self.foreground = foreground
        self.motifs = motifs
    }

    public init(json: JSONValue) throws {
        guard let object = json.object else {
            throw ModelError.invalid("arc needs an object with music, required, turns or foreground.")
        }
        let fields = SoundFields(object, path: "arc")
        if let value = fields["music"] {
            guard case .string(let raw) = value, ["score", "none", "unspecified", "pulse"].contains(raw) else {
                throw ModelError.invalid("arc.music must be \"score\", \"none\" or \"unspecified\".")
            }
            music = raw == "unspecified" ? nil : raw
        }
        required = try Self.entries(fields, "required", parse: Self.requirement)
        turns = try Self.entries(fields, "turns", label: "turns", parse: Self.turn)
        foreground = try Self.entries(fields, "foreground") { entry in
            guard case .string(let id)? = entry["id"], !id.isEmpty else {
                throw ModelError.invalid("\(entry.path).id needs a clip id.")
            }
            let span = try Self.window(entry)
            return Foreground(id: id, from: span.lowerBound, to: span.upperBound)
        }
        // Motif annotations are optional and historically skip malformed entries.
        motifs = (fields["motifs"]?.array ?? []).compactMap { item in
            guard case .string(let id)? = item["id"], !id.isEmpty, let parts = item["parts"]?.array else { return nil }
            return Motif(id: id, parts: parts.compactMap(\.string))
        }
    }

    public static func parse(_ value: JSONValue) throws -> SoundArc {
        try SoundArc(json: value)
    }

    private static func entries<T>(
        _ fields: SoundFields, _ key: String, label: String = "windows", parse: (SoundFields) throws -> T
    ) throws -> [T] {
        guard let value = fields[key] else { return [] }
        guard let list = value.array, list.count <= 24 else {
            throw ModelError.invalid("arc.\(key) needs an array of up to 24 \(label).")
        }
        return try list.enumerated().map { index, item in
            let path = "arc.\(key)[\(index)]"
            guard let object = item.object else { throw ModelError.invalid("\(path) needs an object.") }
            return try parse(SoundFields(object, path: path))
        }
    }

    private static func window(_ entry: SoundFields) throws -> Range<Double> {
        let from = try entry.number("from"), to = try entry.number("to")
        guard from >= 0, to > from else { throw ModelError.invalid("\(entry.path) needs 0 ≤ from < to.") }
        return from..<to
    }

    private static func requirement(_ entry: SoundFields) throws -> Required {
        var role = "music"
        if let raw = entry["role"] {
            guard case .string(let name) = raw, !name.isEmpty else {
                throw ModelError.invalid("\(entry.path).role needs a role name.")
            }
            role = name
        }
        let span = try window(entry)
        let minActive = try entry.optionalNumber("minActive") ?? 0.6
        guard (0...1).contains(minActive) else { throw ModelError.invalid("\(entry.path).minActive must be 0…1.") }
        return Required(role: role, from: span.lowerBound, to: span.upperBound, minActive: minActive)
    }

    private static func turn(_ entry: SoundFields) throws -> Turn {
        let span = try window(entry)
        var quiet = Quiet.all
        if let raw = entry["quiet"] {
            guard case .string(let name) = raw, let value = Quiet(rawValue: name) else {
                throw ModelError.invalid("\(entry.path).quiet must be \"all\" or \"music\".")
            }
            quiet = value
        }
        let depth = try entry.optionalNumber("depthDB") ?? 24
        guard (0...80).contains(depth) else { throw ModelError.invalid("\(entry.path).depthDB must be 0…80 dB.") }
        var marker: String?
        if let raw = entry["marker"] {
            guard case .string(let name) = raw, !name.isEmpty else {
                throw ModelError.invalid("\(entry.path).marker needs a marker name.")
            }
            marker = name
        }
        return Turn(marker: marker, from: span.lowerBound, to: span.upperBound, quiet: quiet, depthDB: depth)
    }

    /// The requirements the critic checks, including an implicit music span for `music: "score"`.
    public func effectiveRequirements(sceneDuration: Double) -> [Required] {
        if music == "score", !required.contains(where: { $0.role == "music" }) {
            return [Required(role: "music", from: 0, to: sceneDuration, minActive: 0.6)]
        }
        return required
    }
}
