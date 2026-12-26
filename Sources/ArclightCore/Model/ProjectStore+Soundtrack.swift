import Foundation

extension ProjectStore {
    /// Move local clips to the project soundtrack as one coordinated edit.
    /// Check the index and every affected scene before removing any clips.
    package func updateSoundtrack(
        _ soundtrack: [AudioRef]?, removing idsByScene: [String: [String]],
        source: ChangeSource, validate: (Scene) throws -> Void
    ) throws -> [Scene] {
        var next = project
        next.soundtrack = soundtrack
        try next.validateSoundtrack()
        guard !idsByScene.isEmpty else {
            try update(project: next)
            return []
        }

        let edits = try idsByScene.sorted(by: { $0.key < $1.key }).map { id, ids in
            try SafeName.component(id, what: "scene id")
            let original = try scene(id)
            let ops: [JSONValue] = ids.map { ["op": "sound", "id": .string($0), "remove": true] }
            let edited = try SceneOps.apply(ops, to: original).scene
            try validate(edited)
            return (edited, "promote \(ids.joined(separator: ", ")) to soundtrack")
        }
        return try coordinated {
            try checkProjectRevision()
            let changes = try edits.map { scene, summary in
                try prepareScene(scene, expectedRev: scene.rev, summary: summary, source: source)
            }
            try installPromotion(changes, project: next)
            for change in changes { finishScene(change) }
            return changes.map(\.saved)
        }
    }

    private func installPromotion(_ changes: [SceneRevision], project: Project) throws {
        // A later snapshot or the index may still fail to write. Keep the exact
        // previous bytes until everything is installed. The store lock stays held.
        let originals = try changes.map { try Data(contentsOf: $0.file) }
        var installed = 0
        do {
            for change in changes {
                try installScene(change)
                installed += 1
            }
            try updateCoordinated(project)
        } catch {
            var unrestored: [String] = []
            for i in (0..<installed).reversed() {
                let change = changes[i]
                do {
                    try restorePromotion(change, original: originals[i])
                } catch {
                    unrestored.append(change.saved.id)
                }
            }
            if !unrestored.isEmpty {
                throw ModelError.invalid(
                    "Soundtrack save failed (\(error)). Check the history for \(unrestored.joined(separator: ", ")).")
            }
            throw error
        }
    }

    private func restorePromotion(_ change: SceneRevision, original: Data) throws {
        let snapshot = historyFile(change.saved.id, change.saved.rev)
        let installed = try Data(contentsOf: snapshot)
        guard try Data(contentsOf: change.file) == installed,
            try JSONDecoder().decode(Scene.self, from: installed) == change.saved
        else { throw ModelError.invalid("Scene changed during soundtrack save.") }
        try original.write(to: change.file, options: .atomic)
        try FileManager.default.removeItem(at: snapshot)
    }
}
