import ArclightCore
import Foundation

extension EditorDocument {
    /// Re-check against the saved revision and all audio inputs. A same-revision
    /// replacement is also caught inside ProjectStore's coordinated scene save.
    private func commitMoment(
        _ next: Scene, replacing expected: Scene, request: MomentRequest, undo: Bool
    ) throws
        -> Scene
    {
        guard !inGesture, busy == nil, existingChats?.runningCount ?? 0 == 0 else { throw MomentError.busy }
        guard saveFailure == nil, reloadFailure == nil, target == .scene(expected.id), scene == expected,
            baseRev == expected.rev, syncedScene == expected, request.project == project,
            let disk = try? ProjectStore(url: url), disk.scenes[expected.id] == expected, disk.project == project,
            request.audioInputs == momentAudioInputs()
        else { throw MomentError.conflict }
        let summary = (undo ? "Undo · " : "") + "Direct a Moment · " + request.scope.title
        let saved: Scene
        do {
            saved = try store.save(scene: next, expectedRev: expected.rev, summary: summary, source: .editor)
        } catch { throw MomentError.save }
        ActivityLog.append(
            ActivityEntry(
                source: .editor, tool: "edit", scene: next.id, summary: summary,
                changed: SceneDiff.diff(expected, next).all, revBefore: expected.rev, revAfter: saved.rev, write: true),
            project: url)
        return saved
    }

    private func adoptMoment(_ saved: Scene) {
        savePending?.cancel()
        savePending = nil
        scene = saved
        syncedScene = saved
        baseRev = saved.rev
        reconcileSceneState()
        nextScan = .distantPast
    }

    func applyMoment() {
        guard momentReady, let proposal = moment.proposal else { return }
        do {
            let saved = try commitMoment(
                proposal.after, replacing: proposal.request.before, request: proposal.request, undo: false)
            discardMoment()
            recordSceneChange()
            adoptMoment(saved)
            moment.receipt = .init(proposal: proposal, saved: saved, sequence: historySequence)
            moment.instruction = ""
            moment.excluded.removeAll()
        } catch {
            if case MomentError.conflict = error { invalidateMoment() }
            moment.error = error.localizedDescription
        }
    }

    /// If editing continued, reverse just the reviewed targets. A conflicting
    /// target (including a later lock) blocks the entire reversal.
    private func reversingMoment(_ receipt: MomentSession.Receipt) -> Scene? {
        let proposal = receipt.proposal
        let original = proposal.request.before
        guard target == .scene(original.id), project == proposal.request.project else { return nil }
        var result = scene
        for item in proposal.scope.editable {
            switch proposal.scope.kind {
            case .unmarked: return nil
            case .layer:
                guard let prior = original.node(item.id), let applied = receipt.saved.node(item.id) else { return nil }
                if prior == applied { continue }
                guard !isLocked(item.id), result.nodes.filter({ $0.id == item.id }).count == 1,
                    let i = result.nodes.firstIndex(where: { $0.id == item.id }), result.nodes[i] == applied
                else { return nil }
                result.nodes[i] = prior
            case .foley:
                guard let prior = original.sound(item.id), let applied = receipt.saved.sound(item.id) else {
                    return nil
                }
                if prior == applied { continue }
                guard let sounds = result.sounds, sounds.filter({ $0.id == item.id }).count == 1,
                    let i = sounds.firstIndex(where: { $0.id == item.id }), sounds[i] == applied
                else { return nil }
                result.sounds?[i] = prior
            }
        }
        return result == scene ? nil : result
    }

    var canUndoMoment: Bool {
        guard let receipt = moment.receipt else { return false }
        return reversingMoment(receipt) != nil
    }

    func undoMoment() {
        guard let receipt = moment.receipt, let next = reversingMoment(receipt) else { return }
        let immediate = undoStack.last?.sequence == receipt.sequence && scene == receipt.saved
        do {
            let saved = try commitMoment(next, replacing: scene, request: receipt.proposal.request, undo: true)
            if immediate, let last = undoStack.popLast() {
                redoStack.append(HistoryEntry(value: scene, sequence: last.sequence))
            } else {
                recordSceneChange()
            }
            adoptMoment(saved)
            moment.receipt = nil
            moment.error = nil
            flash("Revision undone")
        } catch { moment.error = error.localizedDescription }
    }

    func showMomentHistory() {
        if soundStudio.active { setSoundStudioActive(false) }
        PrefChanges.shared.write(Pref.leftVisible, true)
        leftTab = "history"
    }

    struct AudioInput: Equatable, Sendable {
        let modified: Date?
        let size: Int?
        let inode: UInt64?
    }

    func momentAudioInputs() -> [String: AudioInput] {
        let refs = (scene.sounds ?? []) + [scene.audio].compactMap { $0 }
        let names = Set(refs.map(\.src))
        return Dictionary(
            uniqueKeysWithValues: names.map { name in
                let path = AssetPath.url(name, assets: assets).path
                let attributes = try? FileManager.default.attributesOfItem(atPath: path)
                return (
                    name,
                    AudioInput(
                        modified: attributes?[.modificationDate] as? Date, size: attributes?[.size] as? Int,
                        inode: (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value)
                )
            })
    }
}
