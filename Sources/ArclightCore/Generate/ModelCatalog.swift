import Foundation

public enum ModelCatalog {
    public enum Kind: String, Codable, Sendable { case image, model3D }

    public enum Sizing: Equatable, Sendable {
        case pixels(multiple: Int, area: ClosedRange<Int>)
        case aspect(ratios: [String], resolution: String)
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var label: String
        public var price: Double
        public var priceNote: String
        public var bestFor: String
        public var speed: String
        public var transparent = false
        public var seed = false
        public var sizing: Sizing = .pixels(multiple: 16, area: 65_536...4_194_304)
        public var defaults: [String: JSONValue] = [:]
        public var imageField = "image_url"
        public var imageList = false

        public var expensive: Bool { kind == .image ? price > 0.06 : price > 0.35 }
    }

    public static let auto = "auto"
    public static let codexBuiltin = "codex-builtin"

    static let flexibleSize = Sizing.pixels(multiple: 16, area: 65_536...4_194_304)

    public static let images: [Entry] = [
        Entry(
            id: "bytedance/seedream/v5.5/text-to-image", kind: .image, label: "Seedream 5.5", price: 0.03,
            priceNote: "$0.03", bestFor: "photoreal objects, people, textures; transparent cut-outs", speed: "~10 s",
            transparent: true, sizing: .pixels(multiple: 16, area: 921_600...4_624_220)),
        Entry(
            id: "openai/gpt-image-2.6/flare/text-to-image", kind: .image, label: "GPT Image 2.6", price: 0.05,
            priceNote: "~$0.05", bestFor: "exact prompts, lettering, layouts, transparent assets", speed: "~30 s",
            transparent: true, sizing: .pixels(multiple: 16, area: 655_360...8_294_400),
            defaults: ["quality": "high"]),
        Entry(
            id: "fal-ai/z-image/turbo", kind: .image, label: "Z-Image Turbo", price: 0.005, priceNote: "$0.005",
            bestFor: "fast, very cheap drafts and look exploration", speed: "~2 s", seed: true),
        Entry(
            id: "fal-ai/flux-2/klein/4b", kind: .image, label: "FLUX.2 klein", price: 0.009, priceNote: "$0.009",
            bestFor: "cheap drafts with good composition", speed: "~2 s", seed: true),
        Entry(
            id: "fal-ai/flux-2-pro", kind: .image, label: "FLUX.2 pro", price: 0.03, priceNote: "$0.03/MP",
            bestFor: "cinematic scenes and backgrounds", speed: "~8 s", seed: true),
        Entry(
            id: "blackforestlabs/flux-3/text-to-image", kind: .image, label: "FLUX.3", price: 0.048,
            priceNote: "$0.048", bestFor: "highest-detail environments and plates", speed: "~10 s",
            sizing: .aspect(
                ratios: ["21:9", "2:1", "16:9", "3:2", "4:3", "5:4", "1:1", "4:5", "3:4", "2:3", "9:16", "1:2"],
                resolution: "1k")),
        Entry(
            id: "google/nano-banana-2.1", kind: .image, label: "Nano Banana 2.1", price: 0.04, priceNote: "~$0.04",
            bestFor: "following complex scene descriptions", speed: "~15 s", seed: true,
            sizing: .aspect(
                ratios: ["21:9", "16:9", "3:2", "4:3", "5:4", "1:1", "4:5", "3:4", "2:3", "9:16"], resolution: "1K")),
        Entry(
            id: "fal-ai/recraft/v4.1/text-to-image", kind: .image, label: "Recraft V4.1", price: 0.035,
            priceNote: "$0.035", bestFor: "illustration, flat graphics, icons", speed: "~8 s"),
        Entry(
            id: "fal-ai/flux/dev", kind: .image, label: "FLUX.1 dev (legacy)", price: 0.025, priceNote: "$0.025/MP",
            bestFor: "older default; superseded by FLUX.2", speed: "~5 s", seed: true),
    ]

    public static let models3D: [Entry] = [
        Entry(
            id: "fal-ai/trellis", kind: .model3D, label: "Trellis", price: 0.02, priceNote: "$0.02",
            bestFor: "drafts, background props, many copies; rough up close", speed: "~30 s"),
        Entry(
            id: "fal-ai/trellis-2", kind: .model3D, label: "Trellis 2", price: 0.30, priceNote: "$0.30",
            bestFor: "hero objects: clean shape, PBR textures", speed: "~1 min",
            defaults: ["resolution": 1024, "texture_size": 2048]),
        Entry(
            id: "tripo3d/tripo/v2.5/image-to-3d", kind: .model3D, label: "Tripo 2.5", price: 0.30, priceNote: "$0.30",
            bestFor: "characters and creatures, tidy topology", speed: "~1 min", defaults: ["texture": "standard"]),
        Entry(
            id: "fal-ai/hunyuan3d-v3/image-to-3d", kind: .model3D, label: "Hunyuan 3D 3", price: 0.375,
            priceNote: "$0.375", bestFor: "most detailed geometry for close-ups", speed: "~2 min",
            imageField: "input_image_url"),
        Entry(
            id: "fal-ai/hyper3d/rodin/v2", kind: .model3D, label: "Rodin Gen-2", price: 0.40, priceNote: "$0.40",
            bestFor: "product-grade models with 4K textures", speed: "~2 min", imageField: "input_image_urls",
            imageList: true),
        Entry(
            id: "fal-ai/meshy/v6/image-to-3d", kind: .model3D, label: "Meshy 6", price: 0.80, priceNote: "$0.80",
            bestFor: "rigged, animatable characters (expensive)", speed: "~2 min"),
    ]

    public static let alibabaImages: [Entry] = [
        Entry(
            id: "alibaba/qwen-image-3.0-pro", kind: .image, label: "Qwen Image 3.0 Pro", price: 0,
            priceNote: "Token Plan", bestFor: "typography, posters, layouts, photoreal scenes", speed: "~15 s",
            seed: true),
        Entry(
            id: "alibaba/wan2.7-image-pro", kind: .image, label: "Wan 2.7 Image Pro", price: 0,
            priceNote: "Token Plan", bestFor: "cinematic scenes, high-detail composition", speed: "~15 s",
            seed: true),
        Entry(
            id: "alibaba/wan2.7-image", kind: .image, label: "Wan 2.7 Image", price: 0,
            priceNote: "Token Plan", bestFor: "fast visual drafts and exploration", speed: "~8 s",
            seed: true),
    ]

    public static var all: [Entry] { images + alibabaImages + models3D }

    public static func entry(_ id: String) -> Entry? {
        all.first { $0.id == id } ?? alibabaImages.first { AlibabaImageProvider.apiModelName($0.id) == id }
    }

    public static func isAlibabaModel(_ id: String) -> Bool {
        let low = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low.hasPrefix("alibaba/") { return true }
        return alibabaImages.contains { AlibabaImageProvider.apiModelName($0.id).lowercased() == low }
    }

    public static let defaultImage = "bytedance/seedream/v5.5/text-to-image"
    public static let defaultAlibabaImage = "alibaba/qwen-image-3.0-pro"
    public static let defaultModel3D = "fal-ai/trellis-2"

    public enum Purpose: String, CaseIterable, Sendable {
        case photo, draft, graphic, illustration, background
    }

    public static func pick(_ purpose: Purpose?, transparent: Bool) -> String {
        switch purpose {
        case .draft?: return transparent ? defaultImage : "fal-ai/z-image/turbo"
        case .graphic?: return "openai/gpt-image-2.6/flare/text-to-image"
        case .illustration?:
            return transparent ? "openai/gpt-image-2.6/flare/text-to-image" : "fal-ai/recraft/v4.1/text-to-image"
        case .background?: return transparent ? defaultImage : "fal-ai/flux-2-pro"
        case .photo?, nil: return defaultImage
        }
    }

    public static func fallbacks(after id: String, transparent: Bool) -> [String] {
        let chain =
            transparent
            ? [defaultImage, "openai/gpt-image-2.6/flare/text-to-image"]
            : [defaultImage, "fal-ai/flux-2-pro", "fal-ai/z-image/turbo"]
        return Array(chain.filter { $0 != id }.prefix(2))
    }

    public static func pick3D(draft: Bool) -> String { draft ? "fal-ai/trellis" : defaultModel3D }

    public static func summary(_ kind: Kind) -> String {
        (kind == .image ? images : models3D).sorted { $0.price < $1.price }.map {
            "  \($0.id) — \($0.label), \($0.priceNote)\($0.expensive ? " (expensive: ask first)" : ""): \($0.bestFor)"
                + ($0.transparent ? " [transparent]" : "")
        }.joined(separator: "\n")
    }

    static func fit(_ width: Int, _ height: Int, multiple m: Int, area: ClosedRange<Int>) -> (Int, Int) {
        var w = Double(max(width, 1)), h = Double(max(height, 1))
        let a = w * h
        if a < Double(area.lowerBound) {
            let k = (Double(area.lowerBound) / a).squareRoot(); w *= k; h *= k
        } else if a > Double(area.upperBound) {
            let k = (Double(area.upperBound) / a).squareRoot(); w *= k; h *= k
        }
        func snap(_ v: Double, up: Bool) -> Int {
            max(m, Int((up ? (v / Double(m)).rounded(.up) : (v / Double(m)).rounded(.down))) * m)
        }
        var (sw, sh) = (snap(w, up: true), snap(h, up: true))
        if sw * sh > area.upperBound { (sw, sh) = (snap(w, up: false), snap(h, up: false)) }
        return (sw, sh)
    }

    static func nearestRatio(_ width: Int, _ height: Int, in ratios: [String]) -> String {
        let target = log(Double(max(width, 1)) / Double(max(height, 1)))
        func value(_ r: String) -> Double {
            let p = r.split(separator: ":").compactMap { Double($0) }
            return p.count == 2 && p[1] > 0 ? log(p[0] / p[1]) : 0
        }
        return ratios.min { abs(value($0) - target) < abs(value($1) - target) } ?? "1:1"
    }
}
