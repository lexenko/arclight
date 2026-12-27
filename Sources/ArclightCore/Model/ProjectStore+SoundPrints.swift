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
        try save(
            scene: scene, printing: parts, id: \.id, render: { $0.audio }, expectedRev: expectedRev, summary: summary,
            source: source, validate: validate)
    }

    /// Render a single stem at a time into the same staging area used for imports.
    /// The writer lock covers only installation and the final revision check.
    package func save<Part>(
        scene: Scene, printing parts: [Part], id: KeyPath<Part, String>, render: (Part) throws -> Stereo,
        expectedRev: Int, summary: String, source: ChangeSource, validate: (Scene) throws -> Void
    ) throws -> Scene {
        try SafeName.component(scene.id, what: "scene id")
        var seen = Set<String>()
        let slots = try parts.map { part in
            let name = part[keyPath: id]
            guard seen.insert(name).inserted,
                let index = scene.sounds?.firstIndex(where: { $0.id == name })
            else { throw ModelError.invalid("Expected one sound part for '\(name)'.") }
            return index
        }
        return try withSoundAssets(parts, id: id, render: render) { names in
            var resolved = scene
            for (index, name) in zip(slots, names) { resolved.sounds?[index].src = name }
            try validate(resolved)
            return try saveCoordinated(resolved, expectedRev: expectedRev, summary: summary, source: source)
        }
    }

    /// Print a group of stems without placing them on the timeline.
    package func printSounds(_ parts: [SoundPrint]) throws -> [String] {
        try withSoundAssets(parts, id: \.id, render: { $0.audio }) { $0 }
    }

    private func withSoundAssets<Part, T>(
        _ parts: [Part], id: KeyPath<Part, String>, render: (Part) throws -> Stereo, commit: ([String]) throws -> T
    ) throws -> T {
        var staged: [StagedAsset] = []
        defer { for asset in staged { asset.discard() } }
        for part in parts {
            let name = try SafeName.component(AudioFiles.slug(part[keyPath: id]) + ".wav", what: "asset name")
            let asset = try StagedAsset(destination: assetsURL.appendingPathComponent(name))
            staged.append(asset)
            try autoreleasepool { try SceneMix.write(render(part), to: asset.stage) }
        }

        return try withInstalledAssets(staged, commit: commit)
    }
}
