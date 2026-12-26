import CoreText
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
            try saveCoordinated(scene, expectedRev: expectedRev, summary: summary, source: source)
        }
    }

    /// The caller owns the project lock, including when installing new sound assets.
    func saveCoordinated(_ scene: Scene, expectedRev: Int?, summary: String, source: ChangeSource) throws -> Scene {
        let change = try prepareScene(scene, expectedRev: expectedRev, summary: summary, source: source)
        if change.previous == nil {
            try changeIndex(\.scenes, id: scene.id, adding: true) { try installScene(change) }
        } else {
            try installScene(change)
        }
        finishScene(change)
        return change.saved
    }

    /// Resolve the disk revision, install files, then update observers and history.
    /// A soundtrack promotion can check every scene before installing the first.
    struct SceneRevision {
        let file: URL
        let previous: Scene?
        let saved: Scene
        let summary: String
        let source: ChangeSource
    }

    func prepareScene(
        _ scene: Scene, expectedRev: Int?, summary: String, source: ChangeSource
    ) throws -> SceneRevision {
        let file = scenesURL.appendingPathComponent("\(scene.id).json")
        let current = try diskRecord(file, cached: scenes[scene.id], expected: expectedRev, revision: \.rev)
        var saved = scene
        saved.rev = try nextRevision(scene.id, current: current, initial: scene.rev, revision: \.rev, source: source)
        return SceneRevision(file: file, previous: current, saved: saved, summary: summary, source: source)
    }

    func installScene(_ change: SceneRevision) throws {
        let saved = change.saved
        try installRecord(saved, file: change.file, key: saved.id, rev: saved.rev)
    }

    func finishScene(_ change: SceneRevision) {
        let saved = change.saved
        scenes[saved.id] = saved
        appendHistory(
            key: saved.id, rev: saved.rev, summary: change.summary, source: change.source.rawValue,
            changed: SceneDiff.diff(change.previous, saved).all)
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
        try coordinated { try updateCoordinated(p) }
    }

    func checkProjectRevision() throws {
        guard try readIndex() == diskIndex else {
            throw ModelError.invalid("Project settings changed. Reload before editing.")
        }
    }

    func updateCoordinated(_ p: Project) throws {
        try checkProjectRevision()
        try Self.write(p, to: indexURL)
        diskIndex = p
        project = p
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try JSONFormat.pretty().encode(value).write(to: url, options: .atomic)
    }
}
