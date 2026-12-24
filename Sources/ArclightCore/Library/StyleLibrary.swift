import CoreGraphics
import Foundation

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
        guard
            let dirs = try? fm.contentsOfDirectory(
                at: libraryDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else {
            return []
        }
        return dirs.compactMap { dir -> StyleProfile? in
            guard (try? SafeName.id(dir.lastPathComponent)) != nil else { return nil }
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

    private static func styleID(_ name: String) -> String {
        Naming.slug(Naming.latin(name), keeping: Naming.ascii, maxLength: 100, fallback: "style")
    }

    /// Save a new, independent library entry. Publish it only after all its files exist.
    public static func saveSeries(
        _ profile: StyleProfile, named name: String, from store: ProjectStore,
        frame: CGImage?, typography: String? = nil
    ) throws -> StyleProfile {
        var style = profile
        style.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !style.name.isEmpty else { throw ModelError.invalid("Give the style a name.") }
        guard get(style.name) == nil else {
            throw ModelError.invalid("That style already exists. Choose another name.")
        }
        let fm = FileManager.default
        let root = libraryDir
        style.id = Naming.unique(styleID(style.name)) { fm.fileExists(atPath: root.appendingPathComponent($0).path) }
        style.themeTokens = store.project.theme
        style.fromLibrary = nil
        let stage = root.appendingPathComponent(".save-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: stage) }
        let refs = stage.appendingPathComponent("refs")
        try fm.createDirectory(at: refs, withIntermediateDirectories: true)
        try copyReferences(&style, from: store.url, to: refs)
        guard Set(style.references) == Set(profile.references) else {
            throw ModelError.invalid("A reference image is missing. Remove it or relink it before saving.")
        }
        if let frame {
            style.referenceType = typography
            let filename = "frame-\(UUID().uuidString.prefix(8)).png"
            try ImageFile.writePNG(frame, to: refs.appendingPathComponent(filename))
            style.references.insert(filename, at: 0)
        }
        style.updated = Date()
        try JSONFile.write(style, to: stage.appendingPathComponent("style.json"), encoder: JSONEncoder())
        try fm.moveItem(at: stage, to: root.appendingPathComponent(style.id))
        return style
    }

    @discardableResult
    public static func saveToLibrary(_ style: StyleProfile, fromProject project: URL? = nil) throws -> StyleProfile {
        var s = style
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.name.isEmpty else { throw ModelError.invalid("a visual style needs a name") }
        let rawId = s.id.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = rawId.isEmpty ? styleID(s.name) : (try? SafeName.id(rawId)) ?? styleID(rawId)
        let id = try SafeName.id(slug, what: "style id")
        s.id = id
        s.updated = Date()

        let fm = FileManager.default
        let dir = libraryDir.appendingPathComponent(id)
        let refsDir = referenceDir(for: id)
        try fm.createDirectory(at: refsDir, withIntermediateDirectories: true)

        try copyReferences(&s, from: project, to: refsDir)
        try JSONFile.write(s, to: dir.appendingPathComponent("style.json"), encoder: JSONEncoder())
        return s
    }

    private static func copyReferences(_ s: inout StyleProfile, from project: URL?, to refsDir: URL) throws {
        let fm = FileManager.default
        var keptRefs: [String] = []
        var seen: Set<String> = []
        let projectAssets = project.map { $0.appendingPathComponent(ProjectLayout.assets) }
        for rawRef in s.references {
            guard let ref = try? SafeName.component(rawRef, what: "reference asset"), seen.insert(ref).inserted else {
                continue
            }
            let dst = refsDir.appendingPathComponent(ref)
            if let assets = projectAssets {
                let src = assets.appendingPathComponent(ref)
                if fm.fileExists(atPath: src.path) {
                    guard try src.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
                    else { throw ModelError.invalid("Invalid style reference: \(ref)") }
                    _ = try ProjectStore.installAsset(from: src, in: refsDir, replace: true)
                }
            }
            if fm.fileExists(atPath: dst.path) { keptRefs.append(ref) }
        }
        s.references = keptRefs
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
        let sources = try s.references.map { rawRef -> URL in
            let ref = try SafeName.component(rawRef, what: "reference asset")
            let src = refsDir.appendingPathComponent(ref)
            guard (try? src.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                throw ModelError.invalid("Missing style reference: \(ref)")
            }
            return src
        }
        // A previous import can have a suffix if a project asset already had the same name.
        let prior = readProject(store.url)
        let previous = prior?.id == s.id ? prior?.references ?? [] : []
        let imported = try sources.enumerated().map { index, src -> String in
            let original = src.lastPathComponent
            let candidates = previous.indices.contains(index) ? [original, previous[index]] : [original]
            for name in candidates where SafeName.isComponent(name) {
                let dst = store.assetsURL.appendingPathComponent(name)
                if (try? dst.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                    fm.contentsEqual(atPath: src.path, andPath: dst.path)
                {
                    return name
                }
            }
            return try store.importAsset(from: src)
        }
        s.references = imported
        s.fromLibrary = true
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
