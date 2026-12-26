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
        let asset = try StagedAsset(destination: dest)
        defer { asset.discard() }
        try FileManager.default.copyItem(at: source, to: asset.stage)
        return try coordinated(at: assetsURL.deletingLastPathComponent()) {
            try asset.install(replace: replace).lastPathComponent
        }
    }

    func createAsset(_ data: Data, name: String) throws -> String {
        try createAsset(name: name) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    func createAsset(
        name: String, onInstall: (String) throws -> Void = { _ in }, prepare: (URL) throws -> Void
    ) throws -> String {
        let dest = assetsURL.appendingPathComponent(try SafeName.component(name, what: "asset name"))
        let asset = try StagedAsset(destination: dest)
        defer { asset.discard() }
        try prepare(asset.stage)
        return try withInstalledAssets([asset]) { names in
            try onInstall(names[0])
            return names[0]
        }
    }

    /// Number new assets and commit any dependent metadata under one writer
    /// lock. The commit receives final filenames and must not reenter the store.
    func withInstalledAssets<T>(_ staged: [StagedAsset], commit: ([String]) throws -> T) throws -> T {
        return try coordinated {
            var installed: [AssetInstallation] = []
            do {
                for asset in staged { installed.append(try AssetInstallation(asset)) }
                return try commit(installed.map(\.url.lastPathComponent))
            } catch {
                // Never remove a pre-existing file. Roll back only the exclusive
                // renames completed by this call, before releasing the lock.
                for asset in installed { asset.rollback() }
                throw error
            }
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

        /// Requires the project lock. The rename also guards against outside writers.
        func install(replace: Bool) throws -> URL {
            try FileInstall.publish(stage, to: destination, collision: replace ? .replace : .number)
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

/// External tools can replace an asset even while Arclight holds its lock.
/// A rename preserves the inode, so only unlink the file we installed.
private struct AssetInstallation {
    let url: URL
    private let identity: stat

    init(_ asset: ProjectStore.StagedAsset) throws {
        var info = stat()
        guard lstat(asset.stage.path, &info) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        identity = info
        url = try asset.install(replace: false)
    }

    func rollback() {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_dev == identity.st_dev, info.st_ino == identity.st_ino else {
            return
        }
        unlink(url.path)
    }
}
