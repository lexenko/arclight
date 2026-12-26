import Darwin
import Foundation

/// Publish a completed staging path on the destination volume. A checked name
/// can be taken by another writer before the rename, even with a project lock.
enum FileInstall {
    enum Collision { case fail, number, replace }

    @discardableResult
    static func publish(
        _ staged: URL, to target: URL, collision: Collision, directory: Bool = false
    ) throws -> URL {
        var candidate = target
        var index = 1
        while true {
            let result =
                collision == .replace
                ? rename(staged.path, candidate.path)
                : renamex_np(staged.path, candidate.path, UInt32(RENAME_EXCL))
            if result == 0 { return candidate }
            let code = errno
            guard code == EEXIST && collision == .number else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            index += 1
            let ext = directory ? "" : target.pathExtension
            let stem = ext.isEmpty ? target.lastPathComponent : target.deletingPathExtension().lastPathComponent
            let name = "\(stem)-\(index)" + (ext.isEmpty ? "" : "." + ext)
            candidate = target.deletingLastPathComponent().appendingPathComponent(name, isDirectory: directory)
        }
    }

    /// Keep the existing output visible until all data is written and the writer
    /// is closed. The temporary file needs the extension expected by the codec.
    static func replace(_ target: URL, fileExtension: String, write: (URL) throws -> Void) throws {
        let parent = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".\(UUID().uuidString)").appendingPathExtension(fileExtension)
        defer { try? FileManager.default.removeItem(at: stage) }
        try write(stage)
        try publish(stage, to: target, collision: .replace)
    }
}
