import ArclightCore
import Foundation

extension EditorDocument {
    struct SoundRow { let ref: AudioRef; let clip: AudioClip; let peaks: [Float]?; let row: Int }

    func soundRows(onLoad: @escaping () -> Void = {}) -> [SoundRow] {
        let key = LaneMemo.key(scene.sounds ?? [], duration: scene.duration, assets: assets)
        if let m = laneMemo.sounds[scene.id], m.key == key { return m.value }
        let rows = buildSoundRows(onLoad: onLoad)
        if laneMemo.sounds.count > 16 { laneMemo.sounds.removeAll() }
        laneMemo.sounds[scene.id] = (key, rows)
        return rows
    }

    private func buildSoundRows(onLoad: @escaping () -> Void) -> [SoundRow] {
        var placed: [(AudioRef, AudioClip, AudioFileCache.Entry)] = []
        for r in scene.sounds ?? [] {
            if let (c, e) = soundClip(r, onLoad: onLoad) { placed.append((r, c, e)) }
        }
        let order = placed.indices.sorted { (placed[$0].1.start, $0) < (placed[$1].1.start, $1) }
        var rowEnd: [Double] = []
        var rowOf = [Int](repeating: 0, count: placed.count)
        for i in order {
            let c = placed[i].1
            let row = rowEnd.firstIndex { c.start >= $0 - 1e-6 } ?? rowEnd.count
            if row == rowEnd.count { rowEnd.append(c.end) } else { rowEnd[row] = c.end }
            rowOf[i] = row
        }
        return placed.indices.map {
            SoundRow(ref: placed[$0].0, clip: placed[$0].1, peaks: placed[$0].2.peaks, row: rowOf[$0])
        }
    }

    var soundRowCount: Int { soundRows().laneCount }

    func draggedSoundTime(from anchor: Double, by delta: CGFloat, map: TimeMap, bypassSnap: Bool) -> Double {
        let target = anchor + Double(delta / map.pps)
        return bypassSnap ? target : snapTime(target, tolerance: map.snapTolerance, exclude: [anchor])
    }

    func soundClip(_ r: AudioRef, onLoad: @escaping () -> Void = {}) -> (AudioClip, AudioFileCache.Entry)? {
        guard let e = AudioFileCache.shared.entry(SceneAudio.url(r, assets: assets), onLoad: onLoad) else { return nil }
        return (AudioClip(r, fileDuration: e.info.duration, sceneDuration: scene.duration), e)
    }

    func editSounds(_ change: (inout [AudioRef]) -> Void) {
        edit { s in
            var list = s.sounds ?? []
            change(&list)
            s.sounds = list.isEmpty ? nil : list
        }
    }

    func addSound(_ name: String, at t: Double? = nil, role: SoundStemRole? = nil) {
        let id = SceneOps.uniqueSoundId(name, in: scene.sounds ?? [])
        var op: [String: JSONValue] = [
            "op": "sound", "id": .string(id), "src": .string(name),
            "offset": .number(((t ?? time) * 1000).rounded() / 1000),
        ]
        if let role { op["role"] = .string(role.rawValue) }
        apply([.object(op)])
        if soundStudio.active, let placement = soundStemLayout().placement(for: .sound(id: id)) {
            inspectStudioClip(placement)
        }
        flash("Sound \(id) at \(fmt(t ?? time))s")
    }

    func importSound(role: SoundStemRole? = nil) {
        guard let u = FilePicker.files([.audio], message: "Choose a sound effect").first else { return }
        do {
            let name = try store.importAsset(from: u)
            guard SceneAudio.info(SceneAudio.url(AudioRef(src: name), assets: assets)) != nil else {
                flash("Can't read \(name) as audio"); return
            }
            addSound(name, role: role)
        } catch { flash("Could not import the sound: \(error.localizedDescription)") }
    }
}

extension Array where Element == EditorDocument.SoundRow {
    var laneCount: Int { (lazy.map(\.row).max() ?? 0) + 1 }
}
