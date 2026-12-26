import AppKit
import ArclightCore
import SwiftUI

@Observable final class TimelineUIState {
    var soundsCollapsedByScene: [String: Bool] = [:]
    var passageDraft: SoundTimelineRange?
    var selectedKeys: Set<KeyRef> = []
    @ObservationIgnored var clipboard: KeyEdit.Clip?
    @ObservationIgnored var focused = false
    @ObservationIgnored var warnedExpr: Set<String> = []
}

private let timelineUIStates = NSMapTable<EditorDocument, TimelineUIState>.weakToStrongObjects()

extension EditorDocument {
    /// Keep dense arrangements compact in Motion. A disclosure choice belongs to
    /// this scene and survives trips to the stem editor.
    var motionSoundsCollapsed: Bool {
        get {
            guard scene.sounds?.isEmpty == false else { return false }
            return timelineUI.soundsCollapsedByScene[scene.id] ?? (!scene.nodes.isEmpty && soundRowCount > 2)
        }
        set { timelineUI.soundsCollapsedByScene[scene.id] = newValue }
    }

    var timelineUI: TimelineUIState {
        if let s = timelineUIStates.object(forKey: self) { return s }
        let s = TimelineUIState()
        timelineUIStates.setObject(s, forKey: self)
        return s
    }

    private var activeKeys: Set<KeyRef>? {
        let ui = timelineUI
        guard ui.focused else { return nil }
        let k = KeyEdit.existing(scene, ui.selectedKeys)
        return k.isEmpty ? nil : k
    }

    func deleteSelectedKeys() -> Bool {
        guard let keys = activeKeys else {
            // A stale key selection must not turn Delete into a layer deletion.
            guard timelineUI.focused && !timelineUI.selectedKeys.isEmpty else { return false }
            timelineUI.selectedKeys = []
            return true
        }
        edit { $0 = KeyEdit.delete($0, keys) }
        timelineUI.selectedKeys = []
        flash(keys.count == 1 ? "Deleted keyframe" : "Deleted \(keys.count) keyframes")
        return true
    }

    func nudgeSelectedKeys(_ frames: Int) -> Bool {
        guard let keys = activeKeys else { return false }
        let r = KeyEdit.move(scene, keys, by: Double(frames) / fps)
        edit { $0 = r.scene }
        timelineUI.selectedKeys = r.refs
        return true
    }

    func setEase(_ keys: Set<KeyRef>, _ name: String) {
        edit { $0 = KeyEdit.setEase($0, keys, name == "linear" ? nil : Easing(name)) }
    }

    func copyKeys(_ keys: Set<KeyRef>) {
        guard let c = KeyEdit.copy(scene, keys) else { return }
        timelineUI.clipboard = c
        flash(c.items.count == 1 ? "Copied keyframe" : "Copied \(c.items.count) keyframes")
    }

    func pasteKeys() {
        guard let c = timelineUI.clipboard else { return }
        let sources = Set(c.items.map(\.node))
        let target = selection.flatMap { sel in
            scene.node(sel) != nil && !sources.contains(sel) && sources.count == 1 ? sel : nil
        }
        let r = KeyEdit.paste(scene, c, at: (time * fps).rounded() / fps, target: target)
        guard !r.refs.isEmpty else { flash("Nothing to paste onto"); return }
        edit { $0 = r.scene }
        timelineUI.selectedKeys = r.refs
    }

    func addMarkerAtPlayhead() {
        let t = (time * fps).rounded() / fps
        if let m = scene.markers?.first(where: { abs($0.t - t) < 0.5 / fps }) {
            flash("\(m.name) is already here"); return
        }
        let name = MarkerEdit.nextName(scene)
        apply([MarkerEdit.addOp(name, t: t)])
        flash("Added \(name) at \(fmt(t))s")
    }

    func updateMarker(_ name: String, rename: String? = nil, t: Double? = nil, color: String?? = nil) {
        guard let m = scene.marker(name) else { return }
        if let r = rename, r != name, scene.marker(r) != nil { flash("A marker named \(r) already exists"); return }
        apply(MarkerEdit.updateOps(m, name: rename, t: t, color: color))
    }

    func removeMarker(_ name: String) { apply([MarkerEdit.removeOp(name)]) }

    func toggleLoop() {
        loopEnabled.toggle()
        if moment.reviewing {
            flash(loopEnabled ? "Loop preview" : "Play preview once")
            return
        }
        flash(loopEnabled ? (workArea != nil ? "Loop work area" : "Loop on") : "Loop off")
    }

    func importAudio() {
        guard let u = FilePicker.files([.audio], message: "Choose a voiceover or music file").first else { return }
        do {
            let name = try store.importAsset(from: u)
            guard SceneAudio.info(SceneAudio.url(AudioRef(src: name), assets: assets)) != nil else {
                flash("Can't read \(name) as audio"); return
            }
            apply([["op": "scene", "audio": ["src": .string(name)]]])
            flash("Audio: \(name)")
        } catch { flash("Could not import audio: \(error.localizedDescription)") }
    }

    func setAudio(_ change: (inout AudioRef) -> Void) {
        edit { s in
            guard var a = s.audio else { return }
            change(&a)
            s.audio = a
        }
    }

    func removeAudio() { apply([["op": "scene", "audio": .null]]) }
}
