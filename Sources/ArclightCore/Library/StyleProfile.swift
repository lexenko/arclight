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
        case assetStrategy, pipeline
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
        let p = (prefix ?? promptPrefix).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAvoid = (avoid ?? self.avoid)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var out = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { out = p + "\n" + out }
        if !cleanAvoid.isEmpty { out += "\nAvoid: " + cleanAvoid.joined(separator: "; ") }
        return out
    }

    public func promptBlock(projectAssetsURL: URL?) -> String {
        var lines: [String] = []
        func add(_ label: String, _ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { lines.append("- \(label): \(trimmed)") }
        }
        add("Name", name)
        add("Summary", summary)
        add("Medium & rendering", medium)
        add("Palette", palette)
        add("Composition & lighting", composition)
        add("Motion feel", motion)
        if let pipeline { add("Approved layer pipeline", pipeline.rawValue) }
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
            let refLines = references.compactMap { ref -> String? in
                guard let safe = try? SafeName.fileName(ref) else { return nil }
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

public enum StyleLibrary {
    @TaskLocal private static var taskLibraryDir: URL?
    nonisolated(unsafe) public static var userDir: URL = AppPaths.library("styles")

    public static var libraryDir: URL { taskLibraryDir ?? userDir }

    public static func withOverrideLibraryDir<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try $taskLibraryDir.withValue(url, operation: body)
    }

    public static func projectURL(_ project: URL) -> URL { ProjectLayout.hidden("style.json", in: project) }

    public static func readProject(_ project: URL) -> StyleProfile? {
        guard let s = JSONFile.read(StyleProfile.self, from: projectURL(project)), !s.isEmpty else { return nil }
        return s
    }

    public static func writeProject(_ style: StyleProfile?, project: URL) throws {
        let u = projectURL(project)
        guard var s = style, !s.isEmpty else {
            if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
            return
        }
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            s.id = Naming.slug(s.name.isEmpty ? "project-style" : s.name, fallback: "project-style")
        }
        s.updated = Date()
        try JSONFile.write(s, to: u, encoder: JSONEncoder())
    }

    public static func referenceDir(for id: String) -> URL {
        libraryDir.appendingPathComponent(id).appendingPathComponent("refs")
    }

    public static func all() -> [StyleProfile] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: libraryDir, includingPropertiesForKeys: nil) else {
            return []
        }
        return dirs.compactMap { dir -> StyleProfile? in
            let file = dir.appendingPathComponent("style.json")
            guard var s = JSONFile.read(StyleProfile.self, from: file), !s.isEmpty else { return nil }
            s.id = dir.lastPathComponent
            return s
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func get(_ idOrName: String) -> StyleProfile? {
        let q = idOrName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return nil }
        let items = all()
        return items.first { $0.id.lowercased() == q }
            ?? items.first { $0.name.lowercased() == q }
            ?? items.first { Naming.slug($0.name) == Naming.slug(q) }
    }

    @discardableResult
    public static func saveToLibrary(_ style: StyleProfile, fromProject project: URL? = nil) throws -> StyleProfile {
        var s = style
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.name.isEmpty else { throw ModelError.invalid("a visual style needs a name") }
        let rawId = s.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = Naming.slug(rawId.isEmpty ? s.name : rawId, fallback: "style")
        let id = try SafeName.id(slug, what: "style id")
        s.id = id
        s.updated = Date()

        let fm = FileManager.default
        let dir = libraryDir.appendingPathComponent(id)
        let refsDir = referenceDir(for: id)
        try fm.createDirectory(at: refsDir, withIntermediateDirectories: true)

        var keptRefs: [String] = []
        var seen: Set<String> = []
        let projectAssets = project.map { $0.appendingPathComponent(ProjectLayout.assets) }
        for rawRef in s.references {
            guard let ref = try? SafeName.fileName(rawRef), seen.insert(ref).inserted else { continue }
            let dst = refsDir.appendingPathComponent(ref)
            if let assets = projectAssets {
                let src = assets.appendingPathComponent(ref)
                if fm.fileExists(atPath: src.path) {
                    if fm.fileExists(atPath: dst.path) { try? fm.removeItem(at: dst) }
                    try fm.copyItem(at: src, to: dst)
                }
            }
            if fm.fileExists(atPath: dst.path) { keptRefs.append(ref) }
        }
        s.references = keptRefs

        try JSONFile.write(s, to: dir.appendingPathComponent("style.json"), encoder: JSONEncoder())
        return s
    }

    @discardableResult
    public static func applyToProject(
        _ idOrName: String, store: ProjectStore, mergeTheme: Bool = true
    ) throws -> (style: StyleProfile, importedRefs: [String]) {
        guard var s = get(idOrName) else {
            throw ModelError.invalid("no saved visual style '\(idOrName)'")
        }
        let fm = FileManager.default
        let refsDir = referenceDir(for: s.id)
        var imported: [String] = []
        var activeRefs: [String] = []
        for rawRef in s.references {
            guard let ref = try? SafeName.fileName(rawRef) else { continue }
            let src = refsDir.appendingPathComponent(ref)
            let dst = store.assetsURL.appendingPathComponent(ref)
            if fm.fileExists(atPath: src.path) {
                try fm.createDirectory(at: store.assetsURL, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: dst.path) {
                    try fm.copyItem(at: src, to: dst)
                }
                imported.append(ref)
                activeRefs.append(ref)
            } else if fm.fileExists(atPath: dst.path) {
                activeRefs.append(ref)
            }
        }
        s.references = activeRefs
        s.updated = Date()
        try writeProject(s, project: store.url)

        if mergeTheme, let tokens = s.themeTokens, !tokens.isEmpty {
            var p = store.project
            p.theme = p.theme.merging(tokens) { _, new in new }
            try store.update(project: p)
        }
        return (s, imported)
    }

    public static func deleteFromLibrary(_ idOrName: String) throws {
        let targetId = get(idOrName)?.id ?? idOrName
        let id = try SafeName.id(targetId, what: "style id")
        let dir = libraryDir.appendingPathComponent(id)
        guard FileManager.default.fileExists(atPath: dir.path) else {
            throw ModelError.invalid("no saved visual style '\(idOrName)'")
        }
        try FileManager.default.removeItem(at: dir)
    }
}
