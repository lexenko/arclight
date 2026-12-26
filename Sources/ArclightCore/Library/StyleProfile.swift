import Foundation

public struct StyleProfile: Codable, Equatable, Identifiable, Sendable {
    /// How image_generate picks a provider when no model is requested. Persisted with the project style.
    public enum AssetStrategy: String, Codable, Sendable, CaseIterable {
        case auto
        case freeFirst = "free-first"
        case quality

        public var summary: String {
            switch self {
            case .auto: return "provider follows the image model setting"
            case .freeFirst: return "prefer free Alibaba Token Plan generation; paid fal.ai only on an explicit model"
            case .quality: return "prefer fal.ai quality models; every paid call still needs approval"
            }
        }
    }

    public var id: String
    public var name: String
    public var summary: String
    public var medium: String
    public var palette: String
    public var composition: String
    public var motion: String
    public var avoid: [String]
    public var promptPrefix: String
    public var themeTokens: [String: JSONValue]?
    public var references: [String]
    public enum Pipeline: String, Codable, Sendable, CaseIterable {
        case sprites, cutouts, vector, stage3D, plates
    }
    public var pipeline: Pipeline?
    /// A deliberate choice to continue an existing look, even on a blank canvas.
    public var fromLibrary: Bool?
    public var referenceType: String?
    public var assetStrategy: AssetStrategy
    public var updated: Date

    public init(
        id: String = "",
        name: String = "",
        summary: String = "",
        medium: String = "",
        palette: String = "",
        composition: String = "",
        motion: String = "",
        avoid: [String] = [],
        promptPrefix: String = "",
        themeTokens: [String: JSONValue]? = nil,
        references: [String] = [],
        assetStrategy: AssetStrategy = .auto,
        updated: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.medium = medium
        self.palette = palette
        self.composition = composition
        self.motion = motion
        self.avoid = avoid
        self.promptPrefix = promptPrefix
        self.themeTokens = themeTokens
        self.references = references
        self.assetStrategy = assetStrategy
        self.updated = updated
    }

    enum CodingKeys: String, CodingKey {
        case id, name, summary, medium, palette, composition, motion, avoid, promptPrefix, themeTokens, references
        case assetStrategy, pipeline, fromLibrary, referenceType
        case updated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        medium = try c.decodeIfPresent(String.self, forKey: .medium) ?? ""
        palette = try c.decodeIfPresent(String.self, forKey: .palette) ?? ""
        composition = try c.decodeIfPresent(String.self, forKey: .composition) ?? ""
        motion = try c.decodeIfPresent(String.self, forKey: .motion) ?? ""
        avoid = try c.decodeIfPresent([String].self, forKey: .avoid) ?? []
        promptPrefix = try c.decodeIfPresent(String.self, forKey: .promptPrefix) ?? ""
        themeTokens = try c.decodeIfPresent([String: JSONValue].self, forKey: .themeTokens)
        references = try c.decodeIfPresent([String].self, forKey: .references) ?? []
        pipeline = try c.decodeIfPresent(Pipeline.self, forKey: .pipeline)
        assetStrategy = try c.decodeIfPresent(AssetStrategy.self, forKey: .assetStrategy) ?? .auto
        referenceType = try c.decodeIfPresent(String.self, forKey: .referenceType)
        fromLibrary = try c.decodeIfPresent(Bool.self, forKey: .fromLibrary)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? Date()
    }

    public var isEmpty: Bool {
        let textEmpty = [name, summary, medium, palette, composition, motion, promptPrefix].allSatisfy {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return textEmpty && avoid.isEmpty && references.isEmpty && (themeTokens?.isEmpty ?? true)
            && assetStrategy == .auto && pipeline == nil
    }

    /// Compose an image prompt from the persistent style. Explicit overrides replace the stored
    /// values; an empty prefix or an empty avoid list means "none", not "use the stored one".
    public func conditionedPrompt(_ prompt: String, prefix: String? = nil, avoid: [String]? = nil) -> String {
        promptDetails(prompt, prefix: prefix, avoid: avoid).text
    }

    /// Report only the conditioning that made it into the outgoing prompt.
    package func promptDetails(
        _ prompt: String, prefix: String?, avoid: [String]?
    ) -> (text: String, hasPrefix: Bool, avoidCount: Int) {
        let p = (prefix ?? promptPrefix).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAvoid = (avoid ?? self.avoid)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var out = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { out = p + "\n" + out }
        if !cleanAvoid.isEmpty { out += "\nAvoid: " + cleanAvoid.joined(separator: "; ") }
        return (out, !p.isEmpty, cleanAvoid.count)
    }

    /// Retain the rendered type choices, even when layers override the project theme.
    /// Do not include copy, layer names or expressions from the original episode.
    public static func typography(_ nodes: [EvalNode], evaluator: Evaluator, canvas: (Int, Int)) -> String? {
        var samples: [String] = []
        for n in nodes where n.node.type == "text" && n.opacity > 0.05 {
            let input = TextLayoutInput(n, evaluator: evaluator)
            let color = n.color("color") ?? n.color("fill") ?? RGBA.parse(evaluator.resolve("$fg"))
            let size = String(format: "%.1f px, tracking %.1f", input.size, input.tracking)
            let sample = "\(input.font) \(size) \(color?.hex ?? "")"
            if !samples.contains(sample) { samples.append(sample) }
            if samples.count == 6 { break }
        }
        guard !samples.isEmpty else { return nil }
        return "\(canvas.0)×\(canvas.1) · " + samples.joined(separator: " / ")
    }

    public func promptBlock(projectAssetsURL: URL?) -> String {
        var lines: [String] = []
        func add(_ label: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { lines.append("- \(label): \(trimmed)") }
        }
        add("Name", name)
        if fromLibrary == true { add("Source", "Saved series style") }
        add("Summary", summary)
        add("Medium & rendering", medium)
        add("Palette", palette)
        add("Composition & lighting", composition)
        add("Motion feel", motion)
        if let pipeline { add("Project layer pipeline", pipeline.rawValue) }
        add("Image prompt prefix", promptPrefix)
        if assetStrategy != .auto {
            lines.append("- Asset strategy: \(assetStrategy.rawValue) — \(assetStrategy.summary)")
        }
        let cleanAvoid = avoid.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !cleanAvoid.isEmpty {
            lines.append("- Avoid: " + cleanAvoid.joined(separator: "; "))
        }
        if let tokens = themeTokens, !tokens.isEmpty,
            let json = JSONFormat.compactString(JSONValue.object(tokens))
        {
            lines.append("- Theme tokens: \(json)")
        }
        if !references.isEmpty {
            if let referenceType { add("Reference typography", referenceType) }
            let refLines = references.compactMap { ref -> String? in
                guard let safe = try? SafeName.component(ref, what: "reference asset") else { return nil }
                guard let assets = projectAssetsURL else { return safe }
                let file = assets.appendingPathComponent(safe)
                return FileManager.default.fileExists(atPath: file.path) ? "\(safe) (\(file.path))" : safe
            }
            if !refLines.isEmpty {
                lines.append("- Reference assets in project: " + refLines.joined(separator: ", "))
            }
        }
        return lines.joined(separator: "\n")
    }
}
