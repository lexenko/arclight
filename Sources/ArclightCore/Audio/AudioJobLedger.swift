import Foundation

/// One paid audio generation attempt, including rejected outputs. Metadata only: never prompts,
/// voice text or keys. New fields are optional so older JSONL lines still decode.
public struct AudioJob: Codable, Sendable {
    public var time: String
    public var kind: String
    public var model: String
    public var asset: String
    public var duration: Double
    public var price: Double?
    public var priceNote: String
    public var fallbacks: [String]
    public var status: String?
    public var intent: String?
    public var requestedSeconds: Double?
    public var measuredLUFS: Double?
    public var measuredPeak: Double?
    public var requestHash: String?

    public init(
        time: String, kind: String, model: String, asset: String, duration: Double,
        price: Double?, priceNote: String, fallbacks: [String], status: String? = nil, intent: String? = nil,
        requestedSeconds: Double? = nil, measuredLUFS: Double? = nil, measuredPeak: Double? = nil,
        requestHash: String? = nil
    ) {
        self.time = time; self.kind = kind; self.model = model; self.asset = asset
        self.duration = duration; self.price = price; self.priceNote = priceNote; self.fallbacks = fallbacks
        self.status = status; self.intent = intent; self.requestedSeconds = requestedSeconds
        self.measuredLUFS = measuredLUFS; self.measuredPeak = measuredPeak; self.requestHash = requestHash
    }

    public var effectiveStatus: String { status ?? "ok" }
}

public enum AudioJobLedger {
    public static func url(_ store: ProjectStore) -> URL {
        ProjectLayout.hidden("audio-jobs.jsonl", in: store.url)
    }

    public static func record(_ job: AudioJob, in store: ProjectStore) {
        let u = url(store)
        guard PathGuard.isInside(u, root: store.url) else { return }
        JSONL.append(job, to: u)
    }

    public static func jobs(_ store: ProjectStore) -> [AudioJob] {
        let u = url(store)
        guard PathGuard.isInside(u, root: store.url), let s = try? String(contentsOf: u, encoding: .utf8) else {
            return []
        }
        return s.split(separator: "\n").compactMap { try? JSONDecoder().decode(AudioJob.self, from: Data($0.utf8)) }
    }

    /// Most recent successful job whose request hash matches and whose asset still exists.
    public static func generation(forHash hash: String, in store: ProjectStore) -> AudioJob? {
        jobs(store).last { job in
            job.effectiveStatus == "ok" && job.requestHash == hash && !job.asset.isEmpty
                && FileManager.default.fileExists(atPath: store.assetsURL.appendingPathComponent(job.asset).path)
        }
    }

    public static func summary(_ store: ProjectStore) -> String {
        let all = jobs(store)
        guard !all.isEmpty else { return "no audio jobs recorded" }
        let total = all.reduce(0) { $0 + $1.duration }
        let requested = all.reduce(0) { $0 + ($1.requestedSeconds ?? $1.duration) }
        let ok = all.filter { $0.effectiveStatus == "ok" }.count
        let rejected = all.count - ok
        var lines = [
            "\(all.count) audio job(s), \(Format.number(total.rounded(places: 1)))s total"
                + " · ok \(ok), rejected \(rejected) · requested \(Format.number(requested.rounded(places: 1)))s"
        ]
        for (model, group) in Dictionary(grouping: all, by: \.model).sorted(by: { $0.key < $1.key }) {
            lines.append("\(model) ×\(group.count) — \(group[0].priceNote)")
        }
        let known = all.compactMap(\.price)
        if known.isEmpty {
            lines.append("cost: no list prices in Arclight for these models — actual cost depends on fal.ai usage")
        } else {
            lines.append(
                "known list-price estimate: $\(Format.number(known.reduce(0, +))) for \(known.count) job(s)"
                    + (known.count < all.count
                        ? "; \(all.count - known.count) job(s) have no list price in Arclight" : ""))
        }
        lines.append("recent:")
        for j in all.suffix(5) {
            let asset = j.asset.isEmpty ? "(not saved)" : j.asset
            lines.append(
                "  \(j.time) \(j.kind) \(j.effectiveStatus) \(asset) \(Format.number(j.duration.rounded(places: 2)))s (\(j.model))"
            )
        }
        return lines.joined(separator: "\n")
    }
}
