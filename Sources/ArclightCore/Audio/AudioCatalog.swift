public enum AudioCatalog {
    public struct Entry: Sendable {
        public var id: String
        public var kind: AudioAI.Kind
        public var label: String
        public var note: String
        public var minSeconds: Double
        public var maxSeconds: Double
        public var supportsLoop: Bool
        public var supportsInstrumental: Bool
        public var intent: AudioAI.Purpose?
    }

    public static let all: [Entry] = [
        Entry(
            id: "elevenlabs/sound-effects/v3", kind: .sfx, label: "ElevenLabs Sound Effects v3",
            note: "any sound effect from a description, 0.5–30 s, can loop", minSeconds: 0.5, maxSeconds: 30,
            supportsLoop: true, supportsInstrumental: false, intent: .effect),
        Entry(
            id: "fal-ai/elevenlabs/sound-effects/v2", kind: .sfx, label: "ElevenLabs Sound Effects v2",
            note: "older, 0.5–22 s (fallback)", minSeconds: 0.5, maxSeconds: 22, supportsLoop: true,
            supportsInstrumental: false, intent: .effect),
        Entry(
            id: "fal-ai/elevenlabs/music", kind: .music, label: "ElevenLabs Music",
            note: "songs or instrumentals, 3 s – 10 min", minSeconds: 3, maxSeconds: 600, supportsLoop: false,
            supportsInstrumental: true, intent: .score),
        Entry(
            id: "fal-ai/stable-audio-25/text-to-audio", kind: .music, label: "Stable Audio 2.5",
            note: "instrumental music and ambience, up to ~3 min (fallback)", minSeconds: 1, maxSeconds: 190,
            supportsLoop: false, supportsInstrumental: true, intent: .ambience),
        Entry(
            id: "fal-ai/elevenlabs/tts/multilingual-v2", kind: .voice, label: "ElevenLabs Multilingual v2",
            note: "natural voiceover in 29 languages", minSeconds: 0, maxSeconds: 0, supportsLoop: false,
            supportsInstrumental: false, intent: nil),
    ]

    public static func entry(_ id: String) -> Entry? { all.first { $0.id == id } }
    public static func models(_ kind: AudioAI.Kind) -> [Entry] { all.filter { $0.kind == kind } }

    /// Resolve the paid model queue for a request. Catalog allowlist unless advancedModel is set;
    /// fallback models appear only when fallback is true and count toward maxAttempts.
    public static func queue(for r: AudioAI.Request) throws -> [String] {
        if let duration = r.duration, !duration.isFinite {
            throw ImageAIError.failed("audio duration must be finite")
        }
        if let speed = r.speed, !speed.isFinite {
            throw ImageAIError.failed("voice speed must be finite")
        }
        let primary: String
        if let explicit = r.model {
            let key = explicit.lowercased()
            if let e = entry(key) {
                primary = e.id
            } else {
                guard r.advancedModel else {
                    throw ImageAIError.failed(
                        "model '\(explicit)' isn't in Arclight's audio catalog (\(all.map(\.id).joined(separator: ", "))). Use a catalog model or pass advancedModel:true for an unverified endpoint."
                    )
                }
                return [explicit]
            }
        } else {
            primary = primaryModel(for: r)
        }
        guard r.fallback, r.kind != .voice else { return [primary] }
        let full = [primary] + fallbackModels(after: primary, for: r)
        let limit = min(full.count, max(1, r.maxAttempts))
        return Array(full.prefix(limit))
    }

    static func primaryModel(for r: AudioAI.Request) -> String {
        switch r.kind {
        case .voice: return "fal-ai/elevenlabs/tts/multilingual-v2"
        case .music, .sfx:
            switch r.resolvedPurpose ?? (r.kind == .music ? .score : .effect) {
            case .score: return "fal-ai/elevenlabs/music"
            case .ambience:
                let seconds = r.duration ?? 0
                return seconds > 30 ? "fal-ai/stable-audio-25/text-to-audio" : "elevenlabs/sound-effects/v3"
            case .effect: return "elevenlabs/sound-effects/v3"
            }
        }
    }

    static func fallbackModels(after primary: String, for r: AudioAI.Request) -> [String] {
        let chain: [String]
        switch r.resolvedPurpose ?? .effect {
        case .effect:
            chain = ["elevenlabs/sound-effects/v3", "fal-ai/elevenlabs/sound-effects/v2"]
        case .score:
            chain = ["fal-ai/elevenlabs/music", "fal-ai/stable-audio-25/text-to-audio"]
        case .ambience:
            chain = ["elevenlabs/sound-effects/v3", "fal-ai/stable-audio-25/text-to-audio"]
        }
        guard let index = chain.firstIndex(of: primary) else { return [] }
        let after = Array(chain[(index + 1)...])
        guard let raw = r.duration, let target = normalizedSeconds(raw, model: primary) else { return after }
        return after.filter { candidate in
            guard let seconds = normalizedSeconds(raw, model: candidate) else { return false }
            if let e = entry(candidate), e.minSeconds == 0, e.maxSeconds == 0 { return false }
            return abs(seconds - target) < 0.001
        }
    }

    /// Clamp seconds to the catalog entry limits, matching the value sent to the provider.
    public static func normalizedSeconds(_ raw: Double, model: String) -> Double? {
        timing(raw, model: model).seconds
    }

    /// Rounding to provider units is distinct from exceeding a catalog limit.
    /// Estimates report the original duration only when it was out of bounds.
    static func timing(_ raw: Double?, model: String) -> (seconds: Double?, clampedFrom: Double?) {
        guard let raw else { return (model.contains("stable-audio") ? 30 : nil, nil) }
        guard let entry = entry(model) else { return (raw, nil) }
        let bounded = min(entry.maxSeconds, max(entry.minSeconds, raw))
        let seconds: Double
        if model.contains("stable-audio") {
            seconds = bounded.rounded()
        } else if model.contains("elevenlabs/music") {
            seconds = (bounded * 1000).rounded() / 1000
        } else {
            seconds = bounded
        }
        return (seconds, bounded == raw ? nil : raw)
    }

    /// List prices only where Arclight already lists them (ModelCatalog); audio models have no
    /// list price in the code, so their cost stays unknown instead of invented.
    public static func priceInfo(_ model: String) -> (price: Double?, note: String) {
        if let e = ModelCatalog.entry(model) { return (e.price, e.priceNote) }
        return (nil, "no list price in Arclight — see fal.ai pricing")
    }

    public static var summary: String {
        AudioAI.Kind.allCases.map { k in
            "\(k.rawValue): " + models(k).map { "\($0.id) (\($0.label) — \($0.note))" }.joined(separator: "; ")
        }.joined(separator: "\n")
    }
}
