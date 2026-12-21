import CoreGraphics
import Darwin
import Foundation

public enum ExportCollisionPolicy: Sendable {
    case fail, keepBoth
}

/// All intermediate files stay in a private sibling folder on the destination volume.
/// Only a complete file or sequence becomes visible at the requested path.
struct ExportDestination {
    private let target: URL
    private let scratch: URL
    private let policy: ExportCollisionPolicy
    private let directory: Bool
    let staged: URL

    init(_ url: URL, policy: ExportCollisionPolicy, directory: Bool = false) throws {
        let parent = url.deletingLastPathComponent()
        let fm = FileManager.default
        try SafeName.component(url.lastPathComponent, what: "export name")
        if policy == .fail && fm.fileExists(atPath: url.path) { throw Self.collision(url) }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        target = url
        self.policy = policy
        self.directory = directory
        scratch = parent.appendingPathComponent(".arclight-export-" + UUID().uuidString, isDirectory: true)
        staged = scratch.appendingPathComponent(url.lastPathComponent, isDirectory: directory)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    func cleanup() { try? FileManager.default.removeItem(at: scratch) }

    func publish() throws -> URL {
        let ext = directory ? "" : target.pathExtension
        let stem = ext.isEmpty ? target.lastPathComponent : target.deletingPathExtension().lastPathComponent
        var candidate = target
        var index = 1
        // An existence check alone cannot protect against another writer finishing first.
        while renamex_np(staged.path, candidate.path, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            guard code == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
            guard policy == .keepBoth else { throw Self.collision(candidate) }
            index += 1
            let name = "\(stem)-\(index)" + (ext.isEmpty ? "" : "." + ext)
            candidate = target.deletingLastPathComponent().appendingPathComponent(name, isDirectory: directory)
        }
        return candidate
    }

    private static func collision(_ url: URL) -> RenderError {
        .setup("Export destination already exists at \(url.path). Choose a different name or folder.")
    }
}

extension ImageFile {
    public static func exportPNG(_ image: CGImage, to url: URL) throws {
        let destination = try ExportDestination(url, policy: .fail)
        defer { destination.cleanup() }
        try writePNG(image, to: destination.staged)
        _ = try destination.publish()
    }
}
