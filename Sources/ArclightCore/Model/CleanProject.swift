import Darwin
import Foundation

/// A reviewed manifest, generated from typed project data. Never copy the project tree wholesale.
public struct CleanProject: Equatable, Sendable {
    private struct Media: Equatable, Sendable {
        let path: String
        let size: Int
        let date: Date?
        let inode: UInt64
    }
    private let source: URL
    private let previewScene: String?
    private var records: [String: Data] = [:]
    private var media: [Media] = []
    private var audio = Set<String>()
    package var mediaBytes: Int { media.reduce(0) { $0 + $1.size } }
    public var files: [String] { (Array(records.keys) + media.map(\.path)).sorted() }

    public init(project: URL) throws {
        try self.init(project: project, previewScene: nil)
    }

    /// For offscreen rendering only. A draft can be the sole scene in the temporary
    /// project, while normal clean copies always exclude drafts.
    package init(project: URL, previewScene: String?) throws {
        self.previewScene = previewScene
        source = project.resolvingSymlinksInPath()
        try ProjectStore.coordinated(at: source, reading: true) { try collect() }
    }

    private mutating func collect() throws {
        let fm = FileManager.default
        let encoder = JSONFormat.pretty()
        func attributes(_ file: URL, _ type: FileAttributeType) throws -> [FileAttributeKey: Any] {
            let info = try fm.attributesOfItem(atPath: file.path)
            guard info[.type] as? FileAttributeType == type else {
                throw ModelError.invalid(
                    "Cannot share a shortcut, symbolic link or special file: \(file.lastPathComponent)")
            }
            return info
        }
        func read<T: Decodable>(_ path: String) throws -> T {
            let url = source.appendingPathComponent(path)
            _ = try attributes(url, .typeRegular)
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        }
        var project: Project = try read("project.json")
        project.workspace = nil
        if let previewScene {
            project.scenes = [previewScene]
            project.thumbnails = []
        }
        var inventory = MediaInventory()
        inventory.add(project)
        let evaluator = Evaluator(theme: project.theme)
        var scenes: [String] = [], thumbnails: [String] = []
        for folder in ["scenes", "thumbnails"] {
            if previewScene != nil && folder != "scenes" { continue }
            let dir = source.appendingPathComponent(folder)
            guard fm.fileExists(atPath: dir.path) else { continue }
            _ = try attributes(dir, .typeDirectory)
            for file in try fm.contentsOfDirectory(atPath: dir.path).sorted()
            where !file.hasPrefix(".") && file.hasSuffix(".json") {
                let path = folder + "/" + file
                let id = String(file.dropLast(5))
                if let previewScene, id != previewScene { continue }
                try SafeName.component(id)
                if folder == "scenes" {
                    var scene: Scene = try read(path)
                    guard scene.id == id else { throw ModelError.invalid("Scene ID mismatch in \(file)") }
                    if previewScene != nil { scene.draft = nil }
                    if scene.isDraft { project.scenes.removeAll { $0 == id }; continue }
                    evaluator.theme = scene.theme(over: project.theme)
                    inventory.add(scene, evaluator: evaluator)
                    scene.rev = 0
                    records[path] = try encoder.encode(scene)
                    scenes.append(id)
                } else {
                    var page: Thumbnail = try read(path)
                    guard page.id == id else { throw ModelError.invalid("Thumbnail ID mismatch in \(file)") }
                    page.references = nil
                    evaluator.theme = project.theme(for: page)
                    for board in page.artboards { inventory.add(board.nodes, evaluator: evaluator) }
                    page.rev = 0
                    records[path] = try encoder.encode(page)
                    thumbnails.append(id)
                }
            }
        }
        guard Set(project.scenes).isSubset(of: scenes), Set(project.thumbnails).isSubset(of: thumbnails) else {
            throw ModelError.invalid("A scene or thumbnail is missing. Repair the project before sharing.")
        }
        project.scenes += scenes.filter { !project.scenes.contains($0) }
        project.thumbnails += thumbnails.filter { !project.thumbnails.contains($0) }
        records["project.json"] = try encoder.encode(project)
        func visit(_ value: Any) throws {
            if let s = value as? String {
                if s.hasPrefix("/Users/") || s.hasPrefix("file://") || s.hasPrefix("/Volumes/") {
                    throw ModelError.invalid("Remove local file paths or import external media before sharing.")
                }
            } else if let list = value as? [Any] {
                for item in list { try visit(item) }
            } else if let map = value as? [String: Any] {
                for item in map.values { try visit(item) }
            }
        }
        for data in records.values { try visit(JSONSerialization.jsonObject(with: data)) }
        for folder in ["assets", "fonts", "symbols"] {
            let dir = source.appendingPathComponent(folder)
            guard fm.fileExists(atPath: dir.path) else { continue }
            _ = try attributes(dir, .typeDirectory)
            for name in try fm.contentsOfDirectory(atPath: dir.path).sorted() where !name.hasPrefix(".") {
                let url = dir.appendingPathComponent(name)
                switch folder {
                case "fonts": guard ["ttf", "otf", "ttc"].contains(url.pathExtension.lowercased()) else { continue }
                case "symbols": guard url.pathExtension == "json" else { continue }
                default: guard inventory.assets.contains(name) else { continue }
                }
                try SafeName.component(name)
                let info = try attributes(url, .typeRegular)
                media.append(
                    Media(
                        path: folder + "/" + name, size: (info[.size] as? NSNumber)?.intValue ?? 0,
                        date: info[.modificationDate] as? Date,
                        inode: (info[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0))
            }
        }
        let missing = Set(inventory.assets.map { "assets/" + $0 }).subtracting(media.map(\.path))
        guard missing.isEmpty else {
            throw ModelError.invalid("Missing project media: " + missing.sorted().joined(separator: ", "))
        }
        audio = inventory.audio
    }

    public func write(to destination: URL) throws {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath()
        guard parent != source, !parent.path.hasPrefix(source.path + "/") else {
            throw ModelError.invalid("Choose a folder outside this project.")
        }
        let stage = parent.appendingPathComponent(".arclight-share-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        try ProjectStore.coordinated(at: source, reading: true) {
            var latest = self
            latest.records = [:]; latest.media = []
            try latest.collect()
            guard latest == self else { throw ModelError.invalid("The project changed. Review the export again.") }
            for folder in ["assets", "scenes", "thumbnails", "fonts", "symbols"] {
                try fm.createDirectory(at: stage.appendingPathComponent(folder), withIntermediateDirectories: false)
            }
            for (path, data) in records {
                try data.write(to: stage.appendingPathComponent(path), options: .withoutOverwriting)
            }
            for item in media {
                let src = source.appendingPathComponent(item.path), dst = stage.appendingPathComponent(item.path)
                guard
                    copyfile(
                        src.path, dst.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL | COPYFILE_NOFOLLOW))
                        == 0,
                    try fm.attributesOfItem(atPath: dst.path)[.type] as? FileAttributeType == .typeRegular,
                    try dst.resourceValues(forKeys: [.fileSizeKey]).fileSize == item.size
                else { throw ModelError.invalid("Could not export \(item.path)") }
            }
            for name in audio.sorted() {
                let file = stage.appendingPathComponent("assets").appendingPathComponent(name)
                guard let info = SceneAudio.info(file), info.duration > 0 else {
                    throw ModelError.invalid("Unreadable audio in the project copy: \(name)")
                }
            }
            guard renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }
}
