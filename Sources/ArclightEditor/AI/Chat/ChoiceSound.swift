import AVFoundation
import ArclightCore
import SwiftUI

final class ChoiceSoundPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var active: String?
    @Published private(set) var preparing = false
    @Published private(set) var failed: String?
    private var player: AVAudioPlayer?
    private var generation = 0
    private var file: URL?
    var volume: Float = 1 { didSet { player?.volume = volume } }
    // A project can have several cards and a detached chat window. Only one
    // choice should sound at a time, including while its mix is preparing.
    @MainActor private static let previews = NSMapTable<EditorDocument, ChoiceSoundPlayer>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .weakMemory)

    deinit { if let file { try? FileManager.default.removeItem(at: file) } }

    @MainActor func toggleWorld(
        _ option: ChatChoice.Option, sound: ChatChoice.Sound, doc: EditorDocument, frames: ChoiceFrames
    ) {
        toggle(
            ChoiceCard.feelPlaybackKey(for: option.id), sound: sound,
            scene: sound.scene.flatMap { frames.scene(doc, $0) }, doc: doc, world: true)
    }

    @MainActor func toggle(
        _ key: String, sound: ChatChoice.Sound, scene: Scene?, doc: EditorDocument, world: Bool = false
    ) {
        if active == key { stop(); return }
        if let other = Self.previews.object(forKey: doc), other !== self { other.stop() }
        Self.previews.setObject(self, forKey: doc)
        if doc.playing { doc.togglePlay() }
        volume = doc.monitorVolume
        let assets = doc.assets
        stop()
        active = key
        // A card can outlive a remix. Prepare the current assets on every play.
        let request = generation
        preparing = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                try SceneMix.preview(
                    sound.clip, in: scene, replace: sound.replace ?? [], assets: assets, reusePlacedClip: world)
            }
            DispatchQueue.main.async {
                guard let self, self.generation == request else {
                    if case .success(let url) = result { try? FileManager.default.removeItem(at: url) }
                    return
                }
                self.preparing = false
                switch result {
                case .success(let u):
                    self.file = u
                    self.start(u)
                case .failure(let e):
                    self.active = nil
                    self.failed = "\(e)"
                }
            }
        }
    }

    func stop() {
        generation &+= 1
        failed = nil
        preparing = false
        player?.stop()
        player = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        active = nil
    }

    private func start(_ url: URL) {
        guard let p = try? AVAudioPlayer(contentsOf: url) else {
            stop(); failed = "Couldn’t play this preview."; return
        }
        p.delegate = self
        p.volume = volume
        player = p
        if !p.play() { stop(); failed = "Couldn’t play this preview." }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            guard self.player === player else { return }
            self.stop()
            if !flag { self.failed = "Preview playback was interrupted." }
        }
    }
}

struct ChoiceSoundButtons: View {
    let doc: EditorDocument
    @ObservedObject var player: ChoiceSoundPlayer
    let option: ChatChoice.Option
    let sound: ChatChoice.Sound
    var world = false
    let scene: (String) -> Scene?

    var body: some View {
        HStack(spacing: 6) {
            let worldKey = ChoiceCard.feelPlaybackKey(for: option.id)
            button(
                world ? (sound.scene == nil ? "Preview" : "Sound only") : "Sound",
                key: world && sound.scene == nil ? worldKey : "\(option.id):alone", scene: nil,
                help: "Play this sound on its own")
            if let id = sound.scene {
                button(
                    "In the scene", key: world ? worldKey : "\(option.id):scene", scene: id,
                    help: "Play it in the scene's mix, around where it would sit")
            }
            Spacer(minLength: 0)
        }
    }

    private func button(_ title: String, key: String, scene id: String?, help: String) -> some View {
        let on = player.active == key
        return Button {
            player.toggle(key, sound: sound, scene: id.flatMap(scene), doc: doc, world: world)
        } label: {
            HStack(spacing: 4) {
                Group {
                    if on && player.preparing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(
                            systemName: on ? "stop.fill" : doc.monitorVolume == 0 ? "speaker.slash.fill" : "play.fill"
                        )
                        .font(.system(size: 9, weight: .bold))
                    }
                }
                .frame(width: 12)
                Text(title).opacity(on ? 0 : 1).overlay { if on { Text("Stop") } }.font(UI.small.weight(.medium))
            }
            .padding(.horizontal, 8).frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? UI.ai.opacity(0.15) : UI.field))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? UI.ai : UI.fieldBorder))
            .foregroundStyle(on ? UI.ai : UI.text)
        }
        .buttonStyle(.plain).cursor(.pointingHand).help(on ? "Stop preview" : help)
        .accessibilityLabel((on ? "Stop " : "Play ") + option.title + (id == nil ? " alone" : " in the scene"))
    }
}
