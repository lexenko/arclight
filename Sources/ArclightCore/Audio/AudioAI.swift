import CryptoKit
import Foundation

public enum AudioAI {
    public enum Kind: String, CaseIterable, Sendable {
        case sfx, music, voice
    }

    /// What the caller needs the sound for. Tunes model routing, role and ledger intent.
    public enum Purpose: String, CaseIterable, Sendable {
        case effect, ambience, score
    }

    public struct Request: Sendable {
        public var kind: Kind
        public var prompt: String
        public var purpose: Purpose?
        public var duration: Double?
        public var instrumental = true
        public var loop = false
        public var voice: String?
        public var speed: Double?
        public var language: String?
        public var model: String?
        /// Explicit opt-in to a non-catalog fal model id (unverified route, price unavailable).
        public var advancedModel = false
        /// Allow automatic fallback models on request errors. Each fallback is another paid approval.
        public var fallback = false
        /// Maximum paid submissions for this request (default 1; fallback models count toward this).
        public var maxAttempts = 1
        /// Generate anew even when the same request hash already has a saved asset.
        public var force = false
        public init(kind: Kind, prompt: String) { self.kind = kind; self.prompt = prompt }

        public var resolvedPurpose: Purpose? {
            if kind == .voice { return nil }
            if let purpose { return purpose }
            return kind == .music ? .score : .effect
        }
    }

    /// Zero-network cost/routing estimate. Never invents a price.
    public struct Estimate: Equatable, Sendable {
        public var model: String
        public var kind: Kind
        public var purpose: Purpose?
        public var requestedSeconds: Double?
        public var seconds: Double?
        public var clampedFrom: Double?
        public var submissionsAtMost: Int
        public var fallbackChain: [String]
        public var priceNote: String
        public var advancedModel: Bool
    }

    public struct Validation: Equatable, Sendable {
        public enum Status: String, Sendable {
            case ok
            case rejectedSilent = "rejected_silent"
            case rejectedInvalid = "rejected_invalid"
        }

        public var status: Status
        public var duration: Double
        public var momentaryMax: Double?
        public var peakDB: Double?
        public var reason: String?

        public var isAccepted: Bool { status == .ok }
    }

    public struct Result: Sendable {
        public var asset: String
        public var model: String
        public var duration: Double
        public var failed: [String]
        public var reused: Bool
        public init(asset: String, model: String, duration: Double, failed: [String], reused: Bool = false) {
            self.asset = asset; self.model = model; self.duration = duration; self.failed = failed; self.reused = reused
        }
    }

    public static let minimumSeconds = 0.15
    public static let silentMomentaryLUFS = -50.0
    public static let silentPeakDBFS = -40.0
    public static let offlineFallback =
        "offlineFallback: \"sound_phrase\" — do not leave the scene silent: compose an offline score/bed with sound_phrase {voice:\"strings\"|\"felt\"|\"brass\"|\"drone\"|\"organ\"|\"choir\"|\"cello\", notes, dynamics} or sound_synth presets (swell, horizon, braam, tension), and audition bundled beds with sound_search {query:\"\", source:\"local\"}."

    /// Zero-network preflight: resolves the model queue, clamps seconds to provider limits and names the price note.
    public static func preflight(_ r: Request) throws -> Estimate {
        let queue = try AudioCatalog.queue(for: r)
        guard let primary = queue.first else { throw ImageAIError.failed("fal.ai: no audio model to try") }
        let normalized: Double?
        var clampedFrom: Double?
        if let raw = r.duration {
            if let entry = AudioCatalog.entry(primary) {
                let clamped = min(entry.maxSeconds, max(entry.minSeconds, raw))
                normalized = AudioCatalog.normalizedSeconds(raw, model: primary)
                if clamped != raw { clampedFrom = raw }
            } else {
                normalized = raw
            }
        } else {
            normalized = AudioCatalog.defaultSeconds(primary)
        }
        let pricing = AudioCatalog.priceInfo(primary)
        return Estimate(
            model: primary, kind: r.kind, purpose: r.resolvedPurpose, requestedSeconds: r.duration,
            seconds: normalized, clampedFrom: clampedFrom, submissionsAtMost: queue.count,
            fallbackChain: Array(queue.dropFirst()), priceNote: pricing.note, advancedModel: r.advancedModel
        )
    }

    /// Stable SHA-256 of model + prompt + normalized parameters. The prompt itself is never stored.
    public static func requestHash(_ r: Request, model: String, seconds: Double?) -> String {
        let prompt =
            r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var fields: [String] = []
        fields.append(model)
        fields.append(r.kind.rawValue)
        fields.append(r.resolvedPurpose?.rawValue ?? "")
        if let seconds { fields.append(String(Int((seconds * 1000).rounded()))) } else { fields.append("") }
        fields.append(r.instrumental ? "1" : "0")
        fields.append(r.loop ? "1" : "0")
        fields.append(r.voice ?? "")
        if let speed = r.speed { fields.append(String(Int((speed * 100).rounded()))) } else { fields.append("") }
        fields.append(r.language ?? "")
        fields.append(prompt)
        let digest = SHA256.hash(data: Data(fields.joined(separator: "\u{1F}").utf8))
        var hex = ""
        for byte in digest { hex += String(format: "%02x", byte) }
        return hex
    }

    public static func validate(_ generated: GeneratedAudio) -> Validation { validate(generated.data) }

    /// Decode and measure generated audio before it can be written to assets/ or placed in a scene.
    public static func validate(_ data: Data) -> Validation {
        guard data.count <= AudioFiles.maxBytes, let ext = AudioFiles.sniff(data) else {
            return Validation(
                status: .rejectedInvalid, duration: 0,
                reason: "not a playable audio file (wav, mp3, m4a, aiff, flac)")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-audio-check-\(UUID().uuidString).\(ext)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        do {
            try data.write(to: tmp)
        } catch {
            return Validation(status: .rejectedInvalid, duration: 0, reason: "could not inspect the downloaded file")
        }
        let stereo: Stereo
        do {
            stereo = try Stereo.read(tmp)
        } catch {
            return Validation(status: .rejectedInvalid, duration: 0, reason: "the sound could not be decoded")
        }
        guard stereo.count > 0, stereo.l.allSatisfy(\.isFinite), stereo.r.allSatisfy(\.isFinite) else {
            return Validation(
                status: .rejectedInvalid, duration: stereo.duration, reason: "audio contains non-finite samples")
        }
        guard stereo.duration >= minimumSeconds else {
            return Validation(
                status: .rejectedInvalid, duration: stereo.duration,
                reason:
                    "audio is too short (\(Format.number(stereo.duration.rounded(places: 2)))s < \(Format.number(minimumSeconds))s)"
            )
        }
        let d = AudioDescriptors.measure(stereo)
        guard d.duration.isFinite, d.lufs.isFinite, d.momentaryMax.isFinite, d.truePeakDB.isFinite else {
            return Validation(
                status: .rejectedInvalid, duration: stereo.duration, reason: "audio measurements are not finite")
        }
        if d.momentaryMax <= silentMomentaryLUFS, d.truePeakDB <= silentPeakDBFS {
            return Validation(
                status: .rejectedSilent, duration: d.duration, momentaryMax: d.momentaryMax, peakDB: d.truePeakDB,
                reason:
                    "audio is silent (\(Format.number(d.momentaryMax)) LUFS momentary max, peak \(Format.number(d.truePeakDB)) dBFS)"
            )
        }
        return Validation(
            status: .ok, duration: d.duration, momentaryMax: d.momentaryMax, peakDB: d.truePeakDB)
    }

    public static func generate(
        _ r: Request, name: String?, store: ProjectStore, provider: AudioProvider
    ) async throws
        -> Result
    {
        let prompt = r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            throw ImageAIError.failed(r.kind == .voice ? "no text to say" : "describe the sound")
        }
        var req = r
        req.prompt = prompt
        let estimate = try preflight(req)
        let hash = requestHash(req, model: estimate.model, seconds: estimate.seconds)
        if !req.force, let existing = AudioJobLedger.generation(forHash: hash, in: store) {
            return Result(
                asset: existing.asset, model: existing.model, duration: existing.duration, failed: [], reused: true)
        }
        let made = try await provider.audio(req)
        let check = validate(made.data)
        let pricing = AudioCatalog.priceInfo(made.model)
        let failedNames = made.failed.map { $0.components(separatedBy: ": ").first ?? $0 }
        let intent = req.resolvedPurpose?.rawValue
        let requested = estimate.seconds ?? req.duration
        guard check.isAccepted else {
            AudioJobLedger.record(
                AudioJob(
                    time: Timestamp.string(), kind: r.kind.rawValue, model: made.model, asset: "",
                    duration: check.duration, price: nil, priceNote: pricing.note, fallbacks: failedNames,
                    status: check.status.rawValue, intent: intent, requestedSeconds: requested,
                    measuredLUFS: check.momentaryMax, measuredPeak: check.peakDB, requestHash: hash),
                in: store)
            throw ImageAIError.failed(
                "generated audio rejected (\(check.status.rawValue)): \(check.reason ?? "invalid audio"). Nothing was saved or placed. "
                    + offlineFallback)
        }
        let base = AudioFiles.slug(name ?? ((r.kind == .voice ? "voice " : "") + prompt))
        let asset = try AudioFiles.write(made.data, base: base, store: store)
        ImageAI.log(
            store, op: r.kind == .voice ? "voice" : "sound", model: made.model, prompt: prompt, source: nil,
            asset: asset)
        let d = SceneAudio.info(store.assetsURL.appendingPathComponent(asset))?.duration ?? check.duration
        AudioJobLedger.record(
            AudioJob(
                time: Timestamp.string(), kind: r.kind.rawValue, model: made.model, asset: asset, duration: d,
                price: pricing.price, priceNote: pricing.note, fallbacks: failedNames, status: "ok", intent: intent,
                requestedSeconds: requested, measuredLUFS: check.momentaryMax, measuredPeak: check.peakDB,
                requestHash: hash),
            in: store)
        return Result(asset: asset, model: made.model, duration: d, failed: made.failed)
    }
}

public struct GeneratedAudio: Sendable {
    public var data: Data
    public var model: String
    public var failed: [String] = []
    public init(data: Data, model: String, failed: [String] = []) {
        self.data = data; self.model = model; self.failed = failed
    }
}

public protocol AudioProvider: Sendable {
    func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio
}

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
        guard let e = entry(model) else { return raw }
        let clamped = min(e.maxSeconds, max(e.minSeconds, raw))
        if model.contains("stable-audio") { return clamped.rounded() }
        if model.contains("elevenlabs/music") { return (clamped * 1000).rounded() / 1000 }
        return clamped
    }

    static func defaultSeconds(_ model: String) -> Double? {
        model.contains("stable-audio") ? 30 : nil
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

    static func input(model: String, _ r: AudioAI.Request) -> [String: JSONValue] {
        var b: [String: JSONValue] = [:]
        if model.contains("sound-effects") {
            b["text"] = .string(r.prompt)
            if let d = r.duration {
                b["duration_seconds"] = .number(normalizedSeconds(d, model: model) ?? d)
            }
            if r.loop { b["loop"] = true }
            b["output_format"] = "mp3_44100_128"
        } else if model.contains("elevenlabs/music") {
            b["prompt"] = .string(r.prompt)
            if let d = r.duration {
                b["music_length_ms"] = .number(((normalizedSeconds(d, model: model) ?? d) * 1000).rounded())
            }
            b["force_instrumental"] = .bool(r.instrumental)
        } else if model.contains("stable-audio") {
            b["prompt"] = .string(r.prompt + (r.instrumental ? ", instrumental" : ""))
            b["seconds_total"] = .number((normalizedSeconds(r.duration ?? 30, model: model) ?? 30).rounded())
        } else if model.contains("tts") {
            b["text"] = .string(r.prompt)
            if let v = r.voice, !v.isEmpty { b["voice"] = .string(v) }
            if let s = r.speed { b["speed"] = .number(min(1.2, max(0.7, s))) }
            if let l = r.language, !l.isEmpty { b["language_code"] = .string(l) }
        } else {
            b["prompt"] = .string(r.prompt)
            if let d = r.duration { b["duration"] = .number(d) }
        }
        return b
    }

    static func audioURL(in v: JSONValue) -> String? {
        v["audio"]?["url"]?.string ?? v["audio"]?.string ?? v["audio_file"]?["url"]?.string
            ?? v["audio_url"]?["url"]?.string ?? v["audio_url"]?.string
    }
}

extension FalProvider: AudioProvider {
    public func audio(_ r: AudioAI.Request) async throws -> GeneratedAudio {
        var p = self
        p.timeout = max(timeout, r.kind == .music ? 600 : 240)
        let queue = try AudioCatalog.queue(for: r)
        var failed: [String] = []
        var lastError: Error?
        for model in queue {
            do {
                let result = try await p.result(model, AudioCatalog.input(model: model, r))
                guard let url = AudioCatalog.audioURL(in: result) else {
                    throw ImageAIError.failed("fal.ai: no audio in the result")
                }
                return GeneratedAudio(data: try await p.download(url), model: model, failed: failed)
            } catch let e as ImageAIError {
                guard case .http(let code, let body) = e, Self.isRequestError(code) else { throw e }
                failed.append("\(model): HTTP \(code) \(Self.reason(body))")
                lastError = e
            }
        }
        throw lastError ?? ImageAIError.failed("fal.ai: no audio model to try")
    }
}
