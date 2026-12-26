import Darwin
import Foundation

extension ProjectStore {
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
        let asset = try StagedAsset(destination: dest)
        defer { asset.discard() }
        try prepare(asset.stage)
        return try coordinated(at: dest.deletingLastPathComponent().deletingLastPathComponent()) {
            try asset.install(replace: replace).lastPathComponent
        }
    }

    /// Prepare expensive copies or renders outside the project lock. Only the
    /// collision check and final rename need to be serialized with other writers.
    struct StagedAsset {
        let destination: URL
        let stage: URL

        init(destination: URL) throws {
            self.destination = destination
            let assetsURL = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
            var stage = assetsURL.appendingPathComponent(".import-\(UUID().uuidString)")
            if !destination.pathExtension.isEmpty { stage.appendPathExtension(destination.pathExtension) }
            self.stage = stage
        }

        func discard() { try? FileManager.default.removeItem(at: stage) }

        /// Requires the project lock. Never allow a non-replacing rename to
        /// clobber a file installed by an uncoordinated external writer.
        func install(replace: Bool) throws -> URL {
            let dest = destination
            let assetsURL = dest.deletingLastPathComponent()
            var target = dest
            var suffix = 2
            while !replace && FileManager.default.fileExists(atPath: target.path) {
                let ext = dest.pathExtension
                let base = dest.deletingPathExtension().lastPathComponent
                target = assetsURL.appendingPathComponent("\(base)-\(suffix)" + (ext.isEmpty ? "" : ".\(ext)"))
                suffix += 1
            }
            let result =
                replace ? rename(stage.path, target.path) : renamex_np(stage.path, target.path, UInt32(RENAME_EXCL))
            guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return target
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
}
