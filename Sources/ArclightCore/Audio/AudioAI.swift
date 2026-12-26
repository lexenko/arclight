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
        let timing = AudioCatalog.timing(r.duration, model: primary)
        let pricing = AudioCatalog.priceInfo(primary)
        return Estimate(
            model: primary, kind: r.kind, purpose: r.resolvedPurpose, requestedSeconds: r.duration,
            seconds: timing.seconds, clampedFrom: timing.clampedFrom, submissionsAtMost: queue.count,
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
        fields.append(jobField(seconds, scale: 1000))
        fields.append(r.instrumental ? "1" : "0")
        fields.append(r.loop ? "1" : "0")
        fields.append(r.voice ?? "")
        fields.append(jobField(r.speed, scale: 100))
        fields.append(r.language ?? "")
        fields.append(prompt)
        let digest = SHA256.hash(data: Data(fields.joined(separator: "\u{1F}").utf8))
        var hex = ""
        for byte in digest { hex += String(format: "%02x", byte) }
        return hex
    }

    // Reuse existing ledger keys exactly. Unrepresentable values have no legacy
    // spelling and must never trap or alias a valid request.
    private static func jobField(_ value: Double?, scale: Double) -> String {
        guard let value else { return "" }
        if let units = Int(exactly: (value * scale).rounded()) { return String(units) }
        return "raw-" + String(value.bitPattern, radix: 16)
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
