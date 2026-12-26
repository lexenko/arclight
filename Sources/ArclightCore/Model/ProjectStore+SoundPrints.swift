import Darwin
import Foundation

package struct SoundPrint: Sendable {
    package let id: String
    package let audio: Stereo

    package init(id: String, audio: Stereo) {
        self.id = id
        self.audio = audio
    }
}

extension ProjectStore {
    /// Save all rendered stems in one scene revision. The final names depend on
    /// collisions, so validate the resolved scene while holding the project lock.
    /// Validation must not re-enter the store.
    package func save(
        scene: Scene, printing parts: [SoundPrint], expectedRev: Int, summary: String,
        source: ChangeSource, validate: (Scene) throws -> Void
    ) throws -> Scene {
        try SafeName.component(scene.id, what: "scene id")
        var seen = Set<String>()
        let slots = try parts.map { part in
            guard seen.insert(part.id).inserted,
                let index = scene.sounds?.firstIndex(where: { $0.id == part.id })
            else { throw ModelError.invalid("Expected one sound part for '\(part.id)'.") }
            return index
        }
        return try withSoundAssets(parts) { names in
            var resolved = scene
            for (index, name) in zip(slots, names) { resolved.sounds?[index].src = name }
            try validate(resolved)
            return try saveCoordinated(resolved, expectedRev: expectedRev, summary: summary, source: source)
        }
    }

    /// Print a group of stems without placing them on the timeline.
    package func printSounds(_ parts: [SoundPrint]) throws -> [String] {
        try withSoundAssets(parts) { $0 }
    }

    private func withSoundAssets<T>(_ parts: [SoundPrint], commit: ([String]) throws -> T) throws -> T {
        var staged: [StagedAsset] = []
        defer { for asset in staged { asset.discard() } }
        for part in parts {
            let name = try SafeName.component(AudioFiles.slug(part.id) + ".wav", what: "asset name")
            let asset = try StagedAsset(destination: assetsURL.appendingPathComponent(name))
            staged.append(asset)
            try SceneMix.write(part.audio, to: asset.stage)
        }

        return try coordinated {
            var installed: [SoundInstallation] = []
            do {
                for asset in staged { installed.append(try SoundInstallation(asset)) }
                return try commit(installed.map(\.url.lastPathComponent))
            } catch {
                // Never remove a pre-existing file. Roll back only the exclusive
                // renames completed by this call, before releasing the lock.
                for asset in installed { asset.rollback() }
                throw error
            }
        }
    }
}

/// External tools can replace an asset even while Arclight holds its lock.
/// A rename preserves the inode, so only unlink the file we installed.
private struct SoundInstallation {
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
