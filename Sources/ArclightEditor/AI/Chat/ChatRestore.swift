import ArclightCore
import Foundation

struct ChatRestoreResult {
    enum Outcome: Equatable {
        case unchanged, restored, skipped, added, missing, expired, diverged, writeFailed(String), unverified

        var reason: String? {
            switch self {
            case .unchanged, .restored: nil
            case .skipped: "left unchanged"
            case .added: "new scene"
            case .missing: "deleted scene"
            case .expired: "revision unavailable"
            case .diverged: "manual or unrelated changes"
            case .writeFailed(let message): "save failed (\(message))"
            case .unverified: "couldn’t verify the saved revision"
            }
        }
    }

    var outcomes: [String: Outcome] = [:]
    var error: String?
    static var unavailable: Self { Self(error: "The project or checkpoint is unavailable.") }
    var restored: [String] { outcomes.keys.filter { outcomes[$0] == .restored }.sorted() }
    var succeeded: Bool { error == nil && outcomes.values.allSatisfy { $0.reason == nil } }

    var message: String {
        var parts = [String]()
        if !succeeded { parts.append("Scene restore incomplete. The conversation was kept.") }
        if let error { parts.append(error) }
        if !restored.isEmpty { parts.append("Restored scenes: \(restored.joined(separator: ", ")).") }
        for id in outcomes.keys.sorted() {
            if let reason = outcomes[id]?.reason { parts.append("\(id): \(reason).") }
        }
        if succeeded && restored.isEmpty { parts.append("Existing scenes already match the checkpoint.") }
        if !succeeded { parts.append("Review scene History or send a new message.") }
        return parts.joined(separator: " ")
    }
}

extension EditorDocument {
    func chatCheckpoint() -> [String: Int]? {
        guard !inGesture, saveNow().succeeded else { return nil }
        // Use a separate reader so a checkpoint cannot advance the editor's write baseline.
        guard let reader = try? ProjectStore(url: url) else { return nil }
        // A pre-existing same-revision replacement would otherwise restore different content.
        for (id, scene) in reader.scenes {
            if let snapshot = reader.snapshot(id, rev: scene.rev), snapshot != scene { return nil }
        }
        return reader.scenes.mapValues(\.rev)
    }

    @discardableResult
    func revertChat(to checkpoint: [String: Int]?, through end: [String: Int]? = nil) -> ChatRestoreResult {
        guard let checkpoint else { return .unavailable }
        guard !inGesture, existingChats?.runningCount ?? 0 == 0 else {
            return .init(error: "Finish the current edit or chat first.")
        }
        if case .failed(let message) = saveNow() { return .init(error: "Couldn’t save your edits. \(message)") }

        // Reconcile before planning, even if the normal poll has not observed an agent's write yet.
        poll(force: true)
        if let reloadFailure { return .init(error: reloadFailure) }
        var result = ChatRestoreResult()
        var plan = [String: Scene]()
        let current = store.scenes
        let ids = Set(checkpoint.keys).union(current.keys).union((end ?? [:]).keys).sorted()
        for id in ids {
            guard let rev = checkpoint[id] else { result.outcomes[id] = .added; continue }
            guard let scene = current[id] else { result.outcomes[id] = .missing; continue }
            guard let old = store.snapshot(id, rev: rev), old.id == id, old.rev == rev else {
                result.outcomes[id] = .expired
                continue
            }
            var desired = old
            desired.rev = scene.rev
            if desired == scene {
                result.outcomes[id] = .unchanged
                continue
            }
            guard end == nil || end?[id] == scene.rev, rev >= 0, scene.rev > rev,
                store.snapshot(id, rev: scene.rev) == scene
            else {
                result.outcomes[id] = .diverged
                continue
            }
            // A matching end revision alone cannot rule out a manual edit during the turn.
            let entries = store.history(id).filter { $0.rev > rev && $0.rev <= scene.rev }
            guard Set(entries.map(\.rev)).count == scene.rev - rev,
                entries.allSatisfy({ $0.source == ChangeSource.ai.rawValue && $0.summary != "before" })
            else {
                result.outcomes[id] = .diverged
                continue
            }
            plan[id] = old
        }
        let ready = result.succeeded
        for id in plan.keys { result.outcomes[id] = .skipped }
        guard ready, !plan.isEmpty else { return result }

        var expected = current
        for id in plan.keys.sorted() {
            guard let old = plan[id], let scene = current[id] else { continue }
            do {
                let summary = "Restore scene to revision \(old.rev) from chat"
                let saved = try store.save(scene: old, expectedRev: scene.rev, summary: summary, source: .editor)
                expected[id] = saved
                result.outcomes[id] = .unverified
                ActivityLog.append(
                    ActivityEntry(
                        source: .editor, tool: "edit", scene: id, summary: summary,
                        changed: SceneDiff.diff(scene, saved).all, revBefore: scene.rev, revAfter: saved.rev,
                        write: true),
                    project: url)
            } catch {
                result.outcomes[id] = .writeFailed(String(describing: error))
                break
            }
        }

        // Each save is atomic per scene. Re-read even after a later failure to report partial writes.
        poll(force: true)
        if let reloadFailure { result.error = reloadFailure; return result }
        for id in Set(expected.keys).union(store.scenes.keys) {
            if store.scenes[id] != expected[id] || (target == .scene(id) && scene != expected[id]) {
                if case .writeFailed = result.outcomes[id] { continue }
                result.outcomes[id] = .diverged
            } else if result.outcomes[id] == .unverified {
                result.outcomes[id] = .restored
            }
        }
        return result
    }
}
