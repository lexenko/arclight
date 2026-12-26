import ArclightCore
import SwiftUI

extension EditorDocument {
    var monitoredClips: [AudioRef] {
        guard let soloSound else { return scene.resolvedAudibleClips(soloRole: soundStudio.soloStem).map(\.ref) }
        let clip = soloSound == Self.sceneAudioId ? scene.audio : scene.sound(soloSound)
        guard var clip else { return scene.audibleClips }
        clip.mute = nil
        return [clip]
    }

    @discardableResult func nudgeSound(_ frames: Int) -> Bool {
        guard let id = selectedSound else { return false }
        let delta = Double(frames) / fps
        if id == Self.sceneAudioId, let ref = scene.audio {
            edit { $0.audio?.offset = (ref.offset ?? 0) + delta }
        } else if let r = scene.sound(id) {
            editSounds { sounds in
                guard let index = sounds.firstIndex(where: { $0.id == id }) else { return }
                sounds[index].offset = (r.offset ?? 0) + delta
            }
        } else {
            return false
        }
        return true
    }

    func duplicateSound(_ id: String) {
        guard var copy = scene.sound(id) else { return }
        copy.id = SceneOps.uniqueSoundId(copy.src, in: scene.sounds ?? [])
        copy.offset = time
        copy.follow = nil
        editSounds { $0.append(copy) }
        selectedSound = copy.id
    }

    func loopSound(_ clip: AudioRef) {
        guard let (c, _) = soundClip(clip) else { flash("Audio file unavailable"); return }
        let lo = max(0, c.audibleStart - 0.35), hi = min(scene.duration, c.audibleEnd + 0.45)
        guard hi > lo else { flash("Clip is outside the scene"); return }
        playing = false
        workArea = lo...hi
        loopEnabled = true
        time = lo
        followPlayhead()
        togglePlay()
    }
}

struct SoundFollowLayerPicker: View {
    let doc: EditorDocument
    let id: String
    let clip: AudioRef

    var body: some View {
        HStack {
            Text("Follow layer").font(UI.small).foregroundStyle(UI.label2)
            Spacer(minLength: 6)
            ThemedMenu(
                title: clip.follow.flatMap { doc.scene.node($0)?.name ?? $0 } ?? "Independent", stretch: true,
                align: .trailing
            ) { dismiss in
                PopoverMenuRow(title: "Independent", checked: clip.follow == nil) {
                    dismiss(); link(nil)
                }
                PopoverMenuDivider()
                ForEach(doc.scene.nodes, id: \.id) { node in
                    PopoverMenuRow(title: node.name ?? node.id, checked: clip.follow == node.id) {
                        dismiss(); link(node.id)
                    }
                }
            }
            .help("Keep this sound’s timing relative to the layer when its start moves.")
        }
    }

    private func link(_ target: String?) {
        doc.apply([["op": "sound", "id": .string(id), "follow": target.map(JSONValue.string) ?? .null]])
    }
}

struct ClipControls: View {
    @Bindable var doc: EditorDocument
    let id: String
    let clip: AudioRef

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("−6") { doc.nudgeSound(-6) }
                Button("−1") { doc.nudgeSound(-1) }
                Text(String(format: "%.3f s", clip.offset ?? 0)).font(UI.monoSmall)
                    .frame(minWidth: 62)
                Button("+1") { doc.nudgeSound(1) }
                Button("+6") { doc.nudgeSound(6) }
            }.help("Move by frames · ⌥← / → one frame · ⇧⌥← / → six frames")
            HStack {
                Button(doc.soloSound == id ? "Unsolo" : "Solo") { doc.toggleClipSolo(id) }
                    .help("Monitor this clip alone until you change selection. Export stays unchanged.")
                Button("Preview loop") { doc.loopSound(clip) }
                    .help("Repeat this range during playback only. Use Repeat to loop the exported sound.")
                if id != EditorDocument.sceneAudioId {
                    Button("Duplicate") { doc.duplicateSound(id) }.help("Place an independent copy at the playhead")
                }
            }
            if id != EditorDocument.sceneAudioId {
                SoundFollowLayerPicker(doc: doc, id: id, clip: clip)
            }
        }.buttonStyle(PillButtonStyle(compact: true)).padding(10)
    }
}

struct MonitorButton: View {
    @Bindable var doc: EditorDocument
    @State private var shown = false

    private var hasSolo: Bool { doc.soloSound != nil || doc.soundStudio.soloStem != nil }

    var body: some View {
        IconButton(
            symbol: hasSolo ? "headphones" : doc.monitorVolume == 0 ? "speaker.slash" : "speaker.wave.2",
            help: soloHelp, active: hasSolo || doc.monitorVolume != 1
        ) { shown.toggle() }
        .fastPopover(isPresented: $shown, edge: .top, align: .trailing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Monitor · \(Int(doc.monitorVolume * 100))%").font(UI.font)
                if let stem = doc.soundStudio.soloStem {
                    Label("Solo: \(stem.title) stem", systemImage: "headphones")
                        .font(UI.small.weight(.medium)).foregroundStyle(UI.stemTint(stem))
                } else if let clip = doc.soloSound {
                    Label(
                        "Solo: \(clip == EditorDocument.sceneAudioId ? "Scene audio" : clip)", systemImage: "headphones"
                    )
                    .font(UI.small.weight(.medium)).foregroundStyle(UI.accent)
                }
                ThemedCheckbox("Audio scrubbing", isOn: $doc.scrubAudio).font(UI.small).help(
                    "Hear a short preview when dragging the playhead or stepping through frames.")
                ThemedSlider(value: $doc.monitorVolume, in: 0...1).accessibilityLabel("Monitor volume")
                HStack {
                    Button("Mute") { doc.monitorVolume = 0 }
                    Button("Reset") { doc.monitorVolume = 1 }
                    if hasSolo { Button("Clear solo") { doc.clearAnySolo() } }
                }.buttonStyle(PillButtonStyle(compact: true))
            }.popoverChrome(width: 224)
        }
    }

    private var soloHelp: String {
        if let stem = doc.soundStudio.soloStem {
            return "Monitoring \(stem.title) solo · export stays unchanged"
        }
        return "Monitor volume · export stays unchanged"
    }
}
