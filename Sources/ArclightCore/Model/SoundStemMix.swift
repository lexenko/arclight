import Foundation

/// Fixed display roles for Sound Studio stem tracks and persistent scene-level stem mixes.
public enum SoundStemRole: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case music
    case ambience
    case sfx
    case voice

    public var id: String { rawValue }

    /// Fixed display order in Sound Studio: Score, Ambience, Foley, Voice.
    public static let ordered: [SoundStemRole] = [.music, .ambience, .sfx, .voice]

    public var title: String {
        switch self {
        case .music: return "Score"
        case .ambience: return "Ambience"
        case .sfx: return "Foley"
        case .voice: return "Voice"
        }
    }

    /// Resolve a clip's stem role without mutating the underlying `AudioRef`.
    /// Untagged extra clips display under Foley (`sfx`); untagged reference audio displays under Voice (`voice`).
    public static func resolve(_ rawRole: String?, isReference: Bool) -> SoundStemRole {
        if let rawRole, let role = SoundStemRole(rawValue: rawRole) { return role }
        return isReference ? .voice : .sfx
    }

    public static func isKnown(_ rawRole: String?) -> Bool {
        guard let rawRole else { return false }
        return SoundStemRole(rawValue: rawRole) != nil
    }
}

/// Persistent per-stem level trim and mute stored on `Scene.stemMix`.
public struct SoundStemMix: Codable, Equatable, Hashable, Sendable {
    public var gain: Double?
    public var mute: Bool?

    public init(gain: Double? = nil, mute: Bool? = nil) {
        self.gain = gain
        self.mute = mute
    }

    public var effectiveGain: Double { gain ?? 1 }
    public var isMuted: Bool { mute == true }

    public var isNeutral: Bool {
        let unityGain = gain == nil || abs((gain ?? 1) - 1) < 1e-9
        return unityGain && mute != true
    }

    public func validated(role: String) throws -> SoundStemMix {
        if let gain {
            guard gain.isFinite, (0...4).contains(gain) else {
                throw ModelError.invalid("stemMix.\(role).gain must be a finite number in 0…4")
            }
        }
        return self
    }

    public static func normalizedGain(_ gain: Double?) -> Double? {
        guard let gain else { return nil }
        return abs(gain - 1) < 1e-9 ? nil : gain
    }
}

extension Scene {
    /// Returns the stored mix for a role, if present.
    public func stemMix(for role: SoundStemRole) -> SoundStemMix? {
        stemMix?[role.rawValue]
    }

    /// Document edits, tool calls and solo previews all omit neutral entries.
    /// Commit only after the complete change validates.
    package mutating func editStemMix(
        _ role: SoundStemRole, _ change: (inout SoundStemMix) throws -> Void
    ) rethrows {
        var entry = stemMix(for: role) ?? SoundStemMix()
        try change(&entry)
        if entry.isNeutral {
            stemMix?[role.rawValue] = nil
            if stemMix?.isEmpty == true { stemMix = nil }
        } else {
            if stemMix == nil { stemMix = [:] }
            stemMix?[role.rawValue] = entry
        }
    }

    /// Persistent stem gain multiplier for a clip. Returns 1 when `stemMix` is absent or neutral.
    public func effectiveStemGain(for ref: AudioRef, isReference: Bool) -> Double {
        guard let stemMix, !stemMix.isEmpty else { return 1 }
        let role = SoundStemRole.resolve(ref.role, isReference: isReference)
        guard let g = stemMix[role.rawValue]?.gain, g.isFinite else { return 1 }
        return min(4, max(0, g))
    }

    /// Whether a clip is muted by its stem group.
    public func isStemMuted(for ref: AudioRef, isReference: Bool) -> Bool {
        guard let stemMix, !stemMix.isEmpty else { return false }
        let role = SoundStemRole.resolve(ref.role, isReference: isReference)
        return stemMix[role.rawValue]?.isMuted == true
    }

    /// Persistent eligibility check (excludes clip mute, stem mute, and intensity-filtered extra clips).
    public func isClipPersistentlyAudible(_ ref: AudioRef, isReference: Bool) -> Bool {
        guard ref.mute != true, !ref.src.isEmpty else { return false }
        if !isReference, !includesSound(ref) { return false }
        return !isStemMuted(for: ref, isReference: isReference)
    }

    /// Resolved render entries carrying reference identity and effective stem gain while preserving raw `AudioRef`.
    public struct ResolvedClip: Equatable, Sendable {
        public var ref: AudioRef
        public var isReference: Bool
        public var role: SoundStemRole
        public var stemGain: Double
    }

    public func resolvedAudibleClips(soloRole: SoundStemRole? = nil) -> [ResolvedClip] {
        var candidates: [(AudioRef, Bool)] = []
        if let audio { candidates.append((audio, true)) }
        candidates += arrangedSounds.map { ($0, false) }
        return candidates.compactMap { ref, isRef in
            guard isClipPersistentlyAudible(ref, isReference: isRef) else { return nil }
            let role = SoundStemRole.resolve(ref.role, isReference: isRef)
            if let soloRole, role != soloRole { return nil }
            return ResolvedClip(
                ref: ref, isReference: isRef, role: role,
                stemGain: effectiveStemGain(for: ref, isReference: isRef))
        }
    }
}
