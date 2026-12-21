import Darwin
import Foundation

extension ProjectStore {
    /// Lock the stable directory inode. Atomic replacements change file inodes.
    /// Separate opens also serialize independent stores in the same process.
    func coordinated<T>(reading: Bool = false, _ body: () throws -> T) throws -> T {
        try Self.coordinated(at: url, reading: reading, body)
    }

    static func coordinated<T>(at url: URL, reading: Bool = false, _ body: () throws -> T) throws -> T {
        let descriptor = open(url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        while flock(descriptor, reading ? LOCK_SH : LOCK_EX) != 0 {
            if errno != EINTR { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        return try body()
    }

    func diskRecord<T: Decodable & Equatable>(
        _ file: URL, cached: T?, expected: Int?, revision: KeyPath<T, Int>
    ) throws -> T? {
        let disk: T?
        do { disk = try JSONDecoder().decode(T.self, from: Data(contentsOf: file)) } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile
        { disk = nil }
        let current = disk?[keyPath: revision]
        let known = cached?[keyPath: revision]
        guard current == known, disk == cached, expected == nil || expected == current else {
            let actual = current.map { "rev \($0)" } ?? "deleted"
            throw ModelError.invalid(
                "\(file.lastPathComponent) changed (\(actual)). Reopen the latest version or save a copy.")
        }
        return disk
    }

    var indexURL: URL { url.appendingPathComponent(ProjectLayout.projectFile) }

    func readIndex() throws -> Project {
        do { return try JSONDecoder().decode(Project.self, from: Data(contentsOf: indexURL)) } catch {
            throw ModelError.invalid("project.json: \(error)")
        }
    }

    // Change only the affected list, preserving unrelated changes made by another writer.
    func changeIndex(
        _ key: WritableKeyPath<Project, [String]>, id: String, adding: Bool, commit: () throws -> Void
    ) throws {
        let old = try readIndex()
        var next = old
        if adding {
            if !next[keyPath: key].contains(id) { next[keyPath: key].append(id) }
        } else {
            next[keyPath: key].removeAll { $0 == id }
        }
        if old != next { try Self.write(next, to: indexURL) }
        do { try commit() } catch {
            if old != next { try Self.write(old, to: indexURL) }
            throw error
        }
        diskIndex = next
        project = next
    }

    /// Preserve an external editor's changes even when it left the old revision number in place.
    /// Called under the writer lock, after checking the cached record against disk.
    func nextRevision<T: Codable & Equatable>(
        _ key: String, current: T?, initial: Int, revision: WritableKeyPath<T, Int>, source: ChangeSource
    ) throws -> Int {
        func successor(_ last: Int) throws -> Int {
            guard last < Int.max else { throw ModelError.invalid("No more revisions for \(key)") }
            return last + 1
        }
        guard var current else {
            return try successor(max(initial, history(key: key).map(\.rev).max() ?? 0))
        }
        let rev = current[keyPath: revision]
        let snapshot = historyFile(key, rev)
        var last = rev
        if !FileManager.default.fileExists(atPath: snapshot.path) {
            try recordHistory(current, key: key, rev: rev, summary: "before", source: source.rawValue, changed: nil)
        } else if try JSONDecoder().decode(T.self, from: Data(contentsOf: snapshot)) != current {
            last = try successor(max(rev, history(key: key).map(\.rev).max() ?? rev))
            current[keyPath: revision] = last
            try recordHistory(current, key: key, rev: last, summary: "External edit", source: "external", changed: nil)
        }
        return try successor(last)
    }

    // Called under the project writer lock. Do not replace a historical revision if a
    // stale or manually reset revision counter collides with an existing snapshot.
    func writeSnapshot(_ data: Data, to file: URL) throws {
        guard !FileManager.default.fileExists(atPath: file.path) else {
            throw ModelError.invalid(
                "History already contains \(file.lastPathComponent). Save a copy before continuing.")
        }
        try data.write(to: file, options: .atomic)
    }

    func installRecord<T: Encodable>(_ value: T, file: URL, key: String, rev: Int) throws {
        let snapshot = historyFile(key, rev)
        try FileManager.default.createDirectory(at: historyDir(key), withIntermediateDirectories: true)
        let bytes = try JSONFormat.pretty().encode(value)
        try writeSnapshot(bytes, to: snapshot)
        do { try bytes.write(to: file, options: .atomic) } catch {
            try? FileManager.default.removeItem(at: snapshot)
            throw error
        }
    }
}
