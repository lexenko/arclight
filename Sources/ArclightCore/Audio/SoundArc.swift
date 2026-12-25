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
        var music: String?
        if let value = object["music"], !Self.isNull(value) {
            guard case .string(let raw) = value, ["score", "none", "unspecified", "pulse"].contains(raw) else {
                throw ModelError.invalid("arc.music must be \"score\", \"none\" or \"unspecified\".")
            }
            music = raw == "unspecified" ? nil : raw
        }
        var required: [Required] = []
        if let value = object["required"], !Self.isNull(value) {
            guard let list = value.array, list.count <= 24 else {
                throw ModelError.invalid("arc.required needs an array of up to 24 windows.")
            }
            for (index, item) in list.enumerated() {
                guard let entry = item.object else {
                    throw ModelError.invalid("arc.required[\(index)] needs an object.")
                }
                var role = "music"
                if let raw = entry["role"], !Self.isNull(raw) {
                    guard case .string(let s) = raw, !s.isEmpty else {
                        throw ModelError.invalid("arc.required[\(index)].role needs a role name.")
                    }
                    role = s
                }
                let from = try Self.number(entry["from"], "arc.required[\(index)].from")
                let to = try Self.number(entry["to"], "arc.required[\(index)].to")
                guard from >= 0, to > from else {
                    throw ModelError.invalid("arc.required[\(index)] needs 0 ≤ from < to.")
                }
                var minActive = 0.6
                if let raw = entry["minActive"], !Self.isNull(raw) {
                    minActive = try Self.number(raw, "arc.required[\(index)].minActive")
                    guard (0...1).contains(minActive) else {
                        throw ModelError.invalid("arc.required[\(index)].minActive must be 0…1.")
                    }
                }
                required.append(
                    Required(role: role, from: from, to: to, minActive: minActive))
            }
        }
        var turns: [Turn] = []
        if let value = object["turns"], !Self.isNull(value) {
            guard let list = value.array, list.count <= 24 else {
                throw ModelError.invalid("arc.turns needs an array of up to 24 turns.")
            }
            for (index, item) in list.enumerated() {
                guard let entry = item.object else {
                    throw ModelError.invalid("arc.turns[\(index)] needs an object.")
                }
                let from = try Self.number(entry["from"], "arc.turns[\(index)].from")
                let to = try Self.number(entry["to"], "arc.turns[\(index)].to")
                guard from >= 0, to > from else {
                    throw ModelError.invalid("arc.turns[\(index)] needs 0 ≤ from < to.")
                }
                var quiet = Quiet.all
                if let raw = entry["quiet"], !Self.isNull(raw) {
                    guard case .string(let s) = raw, let q = Quiet(rawValue: s) else {
                        throw ModelError.invalid(
                            "arc.turns[\(index)].quiet must be \"all\" or \"music\"."
                        )
                    }
                    quiet = q
                }
                var depthDB = 24.0
                if let raw = entry["depthDB"], !Self.isNull(raw) {
                    depthDB = try Self.number(raw, "arc.turns[\(index)].depthDB")
                    guard (0...80).contains(depthDB) else {
                        throw ModelError.invalid("arc.turns[\(index)].depthDB must be 0…80 dB.")
                    }
                }
                var marker: String?
                if let raw = entry["marker"], !Self.isNull(raw) {
                    guard case .string(let s) = raw, !s.isEmpty else {
                        throw ModelError.invalid("arc.turns[\(index)].marker needs a marker name.")
                    }
                    marker = s
                }
                turns.append(Turn(marker: marker, from: from, to: to, quiet: quiet, depthDB: depthDB))
            }
        }
        var foreground: [Foreground] = []
        if let value = object["foreground"], !Self.isNull(value) {
            guard let list = value.array, list.count <= 24 else {
                throw ModelError.invalid("arc.foreground needs an array of up to 24 windows.")
            }
            for (index, item) in list.enumerated() {
                guard let entry = item.object else {
                    throw ModelError.invalid("arc.foreground[\(index)] needs an object.")
                }
                guard case .string(let id)? = entry["id"], !id.isEmpty else {
                    throw ModelError.invalid("arc.foreground[\(index)].id needs a clip id.")
                }
                let from = try Self.number(entry["from"], "arc.foreground[\(index)].from")
                let to = try Self.number(entry["to"], "arc.foreground[\(index)].to")
                guard from >= 0, to > from else {
                    throw ModelError.invalid("arc.foreground[\(index)] needs 0 ≤ from < to.")
                }
                foreground.append(Foreground(id: id, from: from, to: to))
            }
        }
        var motifs: [Motif] = []
        if let value = object["motifs"], !Self.isNull(value) {
            if let list = value.array {
                for item in list {
                    guard let entry = item.object, case .string(let id)? = entry["id"],
                        let partsValue = entry["parts"]?.array
                    else { continue }
                    let parts = partsValue.compactMap(\.string)
                    if !id.isEmpty { motifs.append(Motif(id: id, parts: parts)) }
                }
            }
        }
        self.init(music: music, required: required, turns: turns, foreground: foreground, motifs: motifs)
    }

    public static func parse(_ value: JSONValue) throws -> SoundArc {
        try SoundArc(json: value)
    }

    private static func isNull(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        if case .null = value { return true }
        return false
    }

    private static func number(_ value: JSONValue?, _ name: String) throws -> Double {
        guard let value, case .number(let n) = value, n.isFinite else {
            throw ModelError.invalid("\(name) needs a finite number.")
        }
        return n
    }

    /// The requirements the critic checks, including an implicit music span for `music: "score"`.
    public func effectiveRequirements(sceneDuration: Double) -> [Required] {
        if music == "score", !required.contains(where: { $0.role == "music" }) {
            return [Required(role: "music", from: 0, to: sceneDuration, minActive: 0.6)]
        }
        return required
    }
}
