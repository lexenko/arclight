import CoreText
import Darwin
import Foundation
import Observation
import os

@Observable public final class ProjectStore {
    public let url: URL
    public internal(set) var project: Project
    public private(set) var scenes: [String: Scene]
    public internal(set) var thumbnails: [String: Thumbnail] = [:]

    public var assetsURL: URL { url.appendingPathComponent(ProjectLayout.assets) }
    var scenesURL: URL { url.appendingPathComponent(ProjectLayout.scenes) }
    var thumbnailsURL: URL { url.appendingPathComponent(ProjectLayout.thumbnails) }

    public init(url: URL) throws {
        self.url = url
        project = Project(name: "")
        scenes = [:]
        try reload()
    }

    @ObservationIgnored var diskIndex: Project?
    private static let fontLock = OSAllocatedUnfairLock(initialState: Set<String>())
    public static func registerFonts(in project: URL) {
        fontLock.withLock { registeredFonts in
            let dir = project.appendingPathComponent("fonts")
            let files =
                (try? FileManager.default.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            for f in files
            where ["ttf", "otf", "ttc"].contains(f.pathExtension.lowercased()) && !registeredFonts.contains(f.path) {
                CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
                registeredFonts.insert(f.path)
            }
        }
    }

    @ObservationIgnored private var decodedScenes: [String: (date: Date?, inode: UInt64, size: Int, scene: Scene)] = [:]
    @ObservationIgnored private var decodedThumbnails:
        [String: (date: Date?, inode: UInt64, size: Int, page: Thumbnail)] = [:]

    private static func fileState(_ f: URL) -> (date: Date?, inode: UInt64, size: Int) {
        let a = try? FileManager.default.attributesOfItem(atPath: f.path)
        return (
            a?[.modificationDate] as? Date, (a?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
            (a?[.size] as? NSNumber)?.intValue ?? -1
        )
    }

    public func reload() throws {
        ProjectStore.registerFonts(in: url)
        try coordinated(reading: true) {
            let original = try readIndex()
            var project = original
            var scenes: [String: Scene] = [:]
            var thumbnails: [String: Thumbnail] = [:]
            var decodedScenes = self.decodedScenes
            var decodedThumbnails = self.decodedThumbnails
            func listing(_ directory: URL, optional: Bool) throws -> [URL] {
                do {
                    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                } catch let error as CocoaError where optional && error.code == .fileReadNoSuchFile { return [] }
            }
            let files = try listing(scenesURL, optional: original.scenes.isEmpty)
            for f in files where f.pathExtension == "json" {
                do {
                    let st = ProjectStore.fileState(f)
                    if let c = decodedScenes[f.path], c.date == st.date, c.inode == st.inode, c.size == st.size,
                        st.date != nil
                    {
                        scenes[c.scene.id] = c.scene
                        continue
                    }
                    let s = try JSONDecoder().decode(Scene.self, from: Data(contentsOf: f))
                    scenes[s.id] = s
                    decodedScenes[f.path] = (st.date, st.inode, st.size, s)
                } catch {
                    throw ModelError.invalid("\(f.lastPathComponent): \(error)")
                }
            }
            let known = Set(scenes.keys)
            let missingScenes = original.scenes.filter { !known.contains($0) }
            guard missingScenes.isEmpty else {
                throw ModelError.invalid(
                    "Missing indexed scenes. Restore the JSON files in scenes/ and retry – "
                        + missingScenes.joined(separator: ", "))
            }
            project.scenes += known.subtracting(original.scenes).sorted()
            for f in try listing(thumbnailsURL, optional: original.thumbnails.isEmpty)
            where f.pathExtension == "json" {
                do {
                    let st = ProjectStore.fileState(f)
                    if let c = decodedThumbnails[f.path], c.date == st.date, c.inode == st.inode, c.size == st.size,
                        st.date != nil
                    {
                        thumbnails[c.page.id] = c.page
                        continue
                    }
                    let p = try JSONDecoder().decode(Thumbnail.self, from: Data(contentsOf: f))
                    thumbnails[p.id] = p
                    decodedThumbnails[f.path] = (st.date, st.inode, st.size, p)
                } catch {
                    throw ModelError.invalid("thumbnails/\(f.lastPathComponent): \(error)")
                }
            }
            let knownThumbnails = Set(thumbnails.keys)
            let missingPages = original.thumbnails.filter { !knownThumbnails.contains($0) }
            guard missingPages.isEmpty else {
                throw ModelError.invalid(
                    "Missing indexed thumbnails. Restore the JSON files in thumbnails/ and retry – "
                        + missingPages.joined(separator: ", "))
            }
            project.thumbnails += knownThumbnails.subtracting(original.thumbnails).sorted()
            self.diskIndex = original
            self.project = project
            self.scenes = scenes
            self.thumbnails = thumbnails
            self.decodedScenes = decodedScenes.filter { scenes[$0.value.scene.id] != nil }
            self.decodedThumbnails = decodedThumbnails.filter { thumbnails[$0.value.page.id] != nil }
        }
    }

    public static func create(at url: URL, name: String) throws -> ProjectStore {
        let fm = FileManager.default
        try fm.createDirectory(at: url.appendingPathComponent(ProjectLayout.scenes), withIntermediateDirectories: true)
        try fm.createDirectory(at: url.appendingPathComponent(ProjectLayout.assets), withIntermediateDirectories: true)
        try JSONFormat.pretty().encode(Project(name: name)).write(
            to: url.appendingPathComponent(ProjectLayout.projectFile), options: .withoutOverwriting)
        return try ProjectStore(url: url)
    }

    public var orderedScenes: [Scene] { project.scenes.compactMap { scenes[$0] }.filter { !$0.isDraft } }
    public var draftScenes: [Scene] { project.scenes.compactMap { scenes[$0] }.filter(\.isDraft) }
    // Conflict copies share the draft flag so they stay out of exports. Preview cleanup must preserve them.
    package static let recoveryPrefix = "recovered-"
    package var recoveryDrafts: [Scene] { draftScenes.filter { $0.id.hasPrefix(Self.recoveryPrefix) } }
    package var previewDrafts: [Scene] { draftScenes.filter { !$0.id.hasPrefix(Self.recoveryPrefix) } }
    public var orderedThumbnails: [Thumbnail] { project.thumbnails.compactMap { thumbnails[$0] } }

    public func scene(_ id: String?) throws -> Scene {
        if let id { guard let s = scenes[id] else { throw ModelError.notFound("scene '\(id)'") }; return s }
        guard let first = orderedScenes.first else { throw ModelError.notFound("project has no scenes") }
        return first
    }

    @discardableResult
    public func save(
        scene: Scene, expectedRev: Int? = nil, summary: String = "edit", source: ChangeSource = .cli
    ) throws -> Scene {
        try SafeName.component(scene.id, what: "scene id")
        return try coordinated {
            let file = scenesURL.appendingPathComponent("\(scene.id).json")
            let current = try diskRecord(file, cached: scenes[scene.id], expected: expectedRev, revision: \.rev)
            var s = scene
            s.rev = try nextRevision(scene.id, current: current, initial: scene.rev, revision: \.rev, source: source)
            let commit = { try self.installRecord(s, file: file, key: s.id, rev: s.rev) }
            if current == nil {
                try changeIndex(\.scenes, id: s.id, adding: true, commit: commit)
            } else {
                try commit()
            }
            scenes[s.id] = s
            appendHistory(
                key: s.id, rev: s.rev, summary: summary, source: source.rawValue,
                changed: SceneDiff.diff(current, s).all)
            return s
        }
    }

    public struct HistoryEntry: Codable, Sendable, Identifiable {
        public var rev: Int
        public var time: String
        public var summary: String
        public var source: String?
        public var changed: [String]?
        public var id: Int { rev }
    }

    public func snapshot(_ id: String, rev: Int) -> Scene? {
        guard SafeName.isComponent(id) else { return nil }
        return JSONFile.read(Scene.self, from: historyFile(id, rev))
    }

    static let historyLimit = 200

    func historyDir(_ id: String) -> URL {
        url.appendingPathComponent(ProjectLayout.history).appendingPathComponent(id)
    }
    func historyFile(_ id: String, _ rev: Int) -> URL { historyDir(id).appendingPathComponent("\(rev).json") }

    func recordHistory<T: Encodable>(
        _ value: T, key: String, rev: Int, summary: String, source: String?, changed: [String]?
    ) throws {
        try FileManager.default.createDirectory(at: historyDir(key), withIntermediateDirectories: true)
        try writeSnapshot(JSONFormat.pretty().encode(value), to: historyFile(key, rev))
        appendHistory(key: key, rev: rev, summary: summary, source: source, changed: changed)
    }

    func appendHistory(key: String, rev: Int, summary: String, source: String?, changed: [String]?) {
        let dir = historyDir(key)
        let e = HistoryEntry(
            rev: rev, time: ISO8601DateFormatter().string(from: Date()), summary: summary,
            source: source, changed: changed?.isEmpty == true ? nil : changed)
        JSONL.append(e, to: dir.appendingPathComponent("log.jsonl"), encoder: JSONEncoder())
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap {
            Int($0.replacingOccurrences(of: ".json", with: ""))
        }.sorted()
        for r in files.dropLast(ProjectStore.historyLimit) {
            try? FileManager.default.removeItem(at: historyFile(key, r))
        }
    }

    public func history(_ id: String) -> [HistoryEntry] { history(key: id) }

    func history(key id: String) -> [HistoryEntry] {
        guard SafeName.isComponent(id),
            let data = try? String(contentsOf: historyDir(id).appendingPathComponent("log.jsonl"), encoding: .utf8)
        else { return [] }
        let all = data.split(separator: "\n").compactMap {
            try? JSONDecoder().decode(HistoryEntry.self, from: Data($0.utf8))
        }
        return all.filter { FileManager.default.fileExists(atPath: historyFile(id, $0.rev).path) }
    }

    @discardableResult
    public func revert(_ id: String, to rev: Int, source: ChangeSource = .cli) throws -> Scene {
        try SafeName.component(id, what: "scene id")
        guard let data = try? Data(contentsOf: historyFile(id, rev)) else {
            throw ModelError.notFound("rev \(rev) of '\(id)'")
        }
        let old = try JSONDecoder().decode(Scene.self, from: data)
        return try save(scene: old, summary: "revert to \(rev)", source: source)
    }

    public func importAsset(from src: URL, name: String? = nil, replace: Bool = false) throws -> String {
        try Self.installAsset(from: src, in: assetsURL, name: name, replace: replace)
    }

    public static func installAsset(
        from src: URL, in assetsURL: URL, name: String? = nil, replace: Bool = false
    ) throws -> String {
        let n = try SafeName.component(name ?? src.lastPathComponent, what: "asset name")
        let dest = assetsURL.appendingPathComponent(n)
        let source = src.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ModelError.invalid("Choose a regular asset file")
        }
        if Self.sameFile(source, dest) { return n }
        return try installAsset(at: dest, replace: replace) { try FileManager.default.copyItem(at: source, to: $0) }
    }

    func createAsset(_ data: Data, name: String) throws -> String {
        try createAsset(name: name) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    func createAsset(name: String, prepare: (URL) throws -> Void) throws -> String {
        let dest = assetsURL.appendingPathComponent(try SafeName.component(name, what: "asset name"))
        return try Self.installAsset(at: dest, replace: false, prepare: prepare)
    }

    private static func installAsset(at dest: URL, replace: Bool, prepare: (URL) throws -> Void) throws -> String {
        let fm = FileManager.default
        let assetsURL = dest.deletingLastPathComponent()
        try fm.createDirectory(at: assetsURL, withIntermediateDirectories: true)
        var stage = assetsURL.appendingPathComponent(".import-\(UUID().uuidString)")
        if !dest.pathExtension.isEmpty { stage.appendPathExtension(dest.pathExtension) }
        defer { try? fm.removeItem(at: stage) }
        try prepare(stage)
        return try coordinated(at: assetsURL.deletingLastPathComponent()) {
            var target = dest
            var suffix = 2
            while !replace && fm.fileExists(atPath: target.path) {
                let ext = dest.pathExtension
                let base = dest.deletingPathExtension().lastPathComponent
                target = assetsURL.appendingPathComponent("\(base)-\(suffix)" + (ext.isEmpty ? "" : ".\(ext)"))
                suffix += 1
            }
            let result =
                replace ? rename(stage.path, target.path) : renamex_np(stage.path, target.path, UInt32(RENAME_EXCL))
            guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return target.lastPathComponent
        }
    }

    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        func identity(_ u: URL) -> (any NSObjectProtocol)? {
            (try? u.resolvingSymlinksInPath().resourceValues(forKeys: [.fileResourceIdentifierKey]))?
                .fileResourceIdentifier as? any NSObjectProtocol
        }
        guard let x = identity(a), let y = identity(b) else {
            return a.standardizedFileURL.resolvingSymlinksInPath() == b.standardizedFileURL.resolvingSymlinksInPath()
        }
        return x.isEqual(y)
    }

    public func deleteScene(_ id: String) throws {
        try SafeName.component(id, what: "scene id")
        try coordinated {
            let file = scenesURL.appendingPathComponent("\(id).json")
            guard try diskRecord(file, cached: scenes[id], expected: nil, revision: \.rev) != nil else {
                throw ModelError.notFound(id)
            }
            try changeIndex(\.scenes, id: id, adding: false) { try FileManager.default.removeItem(at: file) }
            scenes[id] = nil
        }
    }

    public func update(project p: Project) throws {
        try coordinated {
            guard try readIndex() == diskIndex else {
                throw ModelError.invalid("Project settings changed. Reload before editing.")
            }
            try Self.write(p, to: indexURL)
            diskIndex = p
            project = p
        }
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONFormat.pretty().encode(value).write(to: url, options: .atomic)
    }
}
