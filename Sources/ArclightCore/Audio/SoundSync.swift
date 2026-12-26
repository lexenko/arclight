import Foundation

/// Measured sync between exact visual contact times and transient attacks in an isolated
/// render of selected audible clips. Positive milliseconds mean the attack is later than
/// the expected contact.
public struct SoundSync: Equatable, Sendable {
    public static let defaultToleranceMs = 65.0
    public static let maxContacts = 128
    public static let maxClips = 32
    public static let minToleranceMs = 1.0
    public static let maxToleranceMs = 500.0
    public static let maxWindowSeconds = 120.0

    public var times: [Double]
    public var ids: [String]
    public var toleranceMs: Double
    public var toleranceSeconds: Double { toleranceMs / 1000 }

    public init(times: [Double], ids: [String], toleranceMs: Double = SoundSync.defaultToleranceMs) {
        self.times = times
        self.ids = ids
        self.toleranceMs = toleranceMs
    }

    public init(json: JSONValue) throws {
        guard let object = json.object else {
            throw ModelError.invalid(
                "sync needs an object: {times:[scene seconds], ids:[audible clip ids], toleranceMs?:1…500}.")
        }
        let allowed: Set<String> = ["times", "ids", "toleranceMs"]
        if let unknown = object.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw ModelError.invalid("sync.\(unknown) is not supported (allowed: times, ids, toleranceMs).")
        }
        guard let values = object["times"]?.array else {
            throw ModelError.invalid("sync.times must be an array of expected visual contact times in scene seconds.")
        }
        guard !values.isEmpty, values.count <= Self.maxContacts else {
            throw ModelError.invalid("sync.times needs 1…\(Self.maxContacts) contact times.")
        }
        var times: [Double] = []
        times.reserveCapacity(values.count)
        for (index, value) in values.enumerated() {
            guard case .number(let t) = value, t.isFinite else {
                throw ModelError.invalid("sync.times[\(index)] must be a finite number of scene seconds.")
            }
            guard t >= 0 else {
                throw ModelError.invalid("sync.times[\(index)] must be 0 or later.")
            }
            if let previous = times.last, t <= previous {
                throw ModelError.invalid("sync.times must be strictly increasing; check sync.times[\(index)].")
            }
            times.append(t)
        }
        guard let clipValues = object["ids"]?.array else {
            throw ModelError.invalid("sync.ids must be an array of audible clip ids.")
        }
        guard !clipValues.isEmpty, clipValues.count <= Self.maxClips else {
            throw ModelError.invalid("sync.ids needs 1…\(Self.maxClips) clip ids.")
        }
        var ids: [String] = []
        var seen = Set<String>()
        for (index, value) in clipValues.enumerated() {
            guard case .string(let raw) = value, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw ModelError.invalid("sync.ids[\(index)] must be a non-empty clip id.")
            }
            guard raw.count <= 128 else {
                throw ModelError.invalid("sync.ids[\(index)] is too long (maximum 128 characters).")
            }
            guard seen.insert(raw).inserted else {
                throw ModelError.invalid("sync.ids repeats '\(raw)'.")
            }
            ids.append(raw)
        }
        var toleranceMs = Self.defaultToleranceMs
        if let raw = object["toleranceMs"], raw != .null {
            guard case .number(let value) = raw, value.isFinite else {
                throw ModelError.invalid("sync.toleranceMs must be a finite number.")
            }
            guard (Self.minToleranceMs...Self.maxToleranceMs).contains(value) else {
                throw ModelError.invalid(
                    "sync.toleranceMs must be \(Format.number(Self.minToleranceMs))…\(Format.number(Self.maxToleranceMs)) ms."
                )
            }
            toleranceMs = value
        }
        self.init(times: times, ids: ids, toleranceMs: toleranceMs)
    }
}

public struct SoundSyncReport: Equatable, Sendable {
    public struct Contact: Equatable, Sendable {
        public var time: Double
        public var attack: Double?
        public var deltaMs: Double?
        public var nearestExtraAttack: Double?
        public var nearestExtraDeltaMs: Double?

        public var matched: Bool { attack != nil }
    }

    public var contacts: [Contact]
    public var attacks: [Double]
    public var extraAttacks: [Double]
    public var ids: [String]
    public var toleranceMs: Double
    public var window: ClosedRange<Double>

    public var unmatchedContacts: [Contact] { contacts.filter { !$0.matched } }
    public var hasProblems: Bool { !unmatchedContacts.isEmpty || !extraAttacks.isEmpty }

    public var text: String {
        var lines = [
            "sync: \(contacts.count) contact\(contacts.count == 1 ? "" : "s"), \(attacks.count) attack\(attacks.count == 1 ? "" : "s") in \(Self.seconds(window.lowerBound))–\(Self.seconds(window.upperBound))s · tolerance ±\(Format.number(toleranceMs)) ms · isolated clips: \(ids.joined(separator: ", "))"
        ]
        for contact in contacts {
            if let attack = contact.attack, let deltaMs = contact.deltaMs {
                lines.append(
                    "  contact \(Self.seconds(contact.time))s → attack \(Self.seconds(attack))s: \(Self.signedMs(deltaMs)) (within tolerance)"
                )
            } else {
                var line =
                    "  contact \(Self.seconds(contact.time))s → unmatched (no attack within ±\(Format.number(toleranceMs)) ms)"
                if let extra = contact.nearestExtraAttack, let delta = contact.nearestExtraDeltaMs {
                    line += "; nearest extra attack \(Self.seconds(extra))s: \(Self.signedMs(delta))"
                }
                lines.append(line)
            }
        }
        if attacks.isEmpty {
            lines.append("  no transient attacks detected in the isolated selected clips in this window")
        }
        for attack in extraAttacks {
            let nearest = contacts.min { abs($0.time - attack) < abs($1.time - attack) }
            let delta = nearest.map { (attack - $0.time) * 1000 }
            lines.append(
                "  extra attack \(Self.seconds(attack))s"
                    + (nearest.flatMap { c in
                        delta.map { " (nearest contact \(Self.seconds(c.time))s: \(Self.signedMs($0)))" }
                    } ?? "")
            )
        }
        if hasProblems {
            let unmatched = unmatchedContacts.count
            let extra = extraAttacks.count
            var parts: [String] = []
            if unmatched > 0 { parts.append("\(unmatched) unmatched contact\(unmatched == 1 ? "" : "s")") }
            if extra > 0 { parts.append("\(extra) extra attack\(extra == 1 ? "" : "s")") }
            lines.append("sync result: " + parts.joined(separator: ", "))
        } else {
            lines.append(
                "sync result: ok — all \(contacts.count) contact\(contacts.count == 1 ? "" : "s") matched within ±\(Format.number(toleranceMs)) ms, no extra attacks"
            )
        }
        return lines.joined(separator: "\n")
    }

    public static func signedMs(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return String(format: "%+d ms", rounded)
    }

    private static func seconds(_ value: Double) -> String {
        String(format: "%.3f", value)
    }
}
