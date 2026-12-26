import ArclightCore
import Foundation

extension EditorDocument {
    /// Changes from A to the editable scene, including muted and intensity-excluded clips.
    var soundChangeSummary: String {
        guard let a = soundStudio.comparison.baselineScene, a.id == scene.id else { return "" }
        var changes = [String]()
        if a.audio != scene.audio { changes.append("Reference audio") }
        if a.sounds != scene.sounds {
            let before = a.sounds?.count ?? 0
            let after = scene.sounds?.count ?? 0
            changes.append(before == after ? "Clips edited" : "Clips \(before) → \(after)")
        }
        if a.stemMix != scene.stemMix { changes.append("Stem mix") }
        if a.soundIntensity != scene.soundIntensity { changes.append("Intensity") }
        if a.room != scene.room { changes.append("Room") }
        if a.loudness != scene.loudness { changes.append("Loudness") }
        return changes.joined(separator: " · ")
    }

    var soundRestoreDisabledReason: String? {
        guard let a = soundStudio.comparison.baselineScene else { return "Capture A first." }
        guard canOpenSoundStudio, target == .scene(a.id), scene.id == a.id, switching == nil else {
            return "Open the scene where A was captured."
        }
        guard !inGesture, busy == nil, existingChats?.runningCount ?? 0 == 0 else {
            return "Finish the current edit or chat first."
        }
        guard saveFailure == nil, reloadFailure == nil else { return "Resolve the project save or reload error first." }
        guard !soundChangeSummary.isEmpty else { return "Sound already matches A." }
        let clips = (a.sounds ?? []) + [a.audio].compactMap { $0 }
        for layer in clips.compactMap(\.follow) where scene.node(layer) == nil {
            return "A follows a missing layer ‘\(layer)’."
        }
        for src in Set(clips.map(\.src)) {
            let path = AssetPath.url(src, assets: assets).path
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory), !directory.boolValue,
                FileManager.default.isReadableFile(atPath: path)
            else { return "Missing audio in A – \(src)" }
        }
        return nil
    }

    var canRestoreSoundBaseline: Bool { soundRestoreDisabledReason == nil }

    @discardableResult
    func restoreSoundBaseline() -> Bool {
        if let reason = soundRestoreDisabledReason {
            flash(reason)
            return false
        }
        let comparison = soundStudio.comparison
        guard let a = comparison.baselineScene else { return false }
        // A writer may have committed since the last poll. Keep pending local edits intact.
        guard let disk = try? ProjectStore(url: url).scenes[a.id], disk == syncedScene else {
            flash("The saved scene changed or is unavailable. Review it before restoring A.")
            return false
        }

        playing = false
        clearAnySolo()
        // Replace the ordered list intact. Legacy IDs can be absent or ambiguous.
        edit(grow: false) { s in
            s.audio = a.audio
            s.sounds = a.sounds
            s.loudness = a.loudness
            s.soundIntensity = a.soundIntensity
            s.stemMix = a.stemMix
            s.room = a.room
        }
        if let id = selectedSound {
            let valid =
                id == Self.sceneAudioId ? a.audio != nil : !id.isEmpty && a.sounds?.filter { $0.id == id }.count == 1
            if !valid { selectedSound = nil }
        }
        soundStudio.slotCache.clear()
        comparison.candidateScene = nil
        comparison.candidateLabel = nil
        comparison.side = .b
        comparison.active = true
        prepareSoundComparison()
        return true
    }
}
