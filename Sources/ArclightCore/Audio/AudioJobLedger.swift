import Foundation

/// One successful paid audio generation. Metadata only: never prompts, voice text or keys.
public struct AudioJob: Codable, Sendable {
    public var time: String
    public var kind: String
    public var model: String
    public var asset: String
    public var duration: Double
    public var price: Double?
    public var priceNote: String
    public var fallbacks: [String]

    public init(
        time: String, kind: String, model: String, asset: String, duration: Double,
        price: Double?, priceNote: String, fallbacks: [String]
    ) {
        self.time = time; self.kind = kind; self.model = model; self.asset = asset
        self.duration = duration; self.price = price; self.priceNote = priceNote; self.fallbacks = fallbacks
    }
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

    public static func summary(_ store: ProjectStore) -> String {
        let all = jobs(store)
        guard !all.isEmpty else { return "no audio jobs recorded" }
        let total = all.reduce(0) { $0 + $1.duration }
        var lines = ["\(all.count) audio job(s), \(Format.number(total.rounded(places: 1)))s total"]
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
            lines.append(
                "  \(j.time) \(j.kind) \(j.asset) \(Format.number(j.duration.rounded(places: 2)))s (\(j.model))")
        }
        return lines.joined(separator: "\n")
    }
}
