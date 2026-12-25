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

    deinit { if let file { try? FileManager.default.removeItem(at: file) } }

    func toggle(_ key: String, sound: ChatChoice.Sound, scene: Scene?, assets: URL?, world: Bool = false) {
        if active == key { stop(); return }
        stop()
        active = key
        failed = nil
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
        preparing = false
        player?.stop()
        player = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        active = nil
    }

    private func start(_ url: URL) {
        guard let p = try? AVAudioPlayer(contentsOf: url) else {
            active = nil; failed = "can't play the preview"; return
        }
        p.delegate = self
        player = p
        if !p.play() { stop(); failed = "can’t play the preview" }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { if self.player === player { self.active = nil; self.player = nil } }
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
            button("Sound", key: "\(option.id):alone", scene: nil, help: "Play this sound on its own")
            if let id = sound.scene {
                button(
                    "In the scene", key: "\(option.id):scene", scene: id,
                    help: "Play it in the scene's mix, around where it would sit")
            }
            Spacer(minLength: 0)
        }
    }

    private func button(_ title: String, key: String, scene id: String?, help: String) -> some View {
        let on = player.active == key
        return Button {
            player.toggle(key, sound: sound, scene: id.flatMap(scene), assets: doc.assets, world: world)
        } label: {
            HStack(spacing: 4) {
                if on && player.preparing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: on ? "stop.fill" : "play.fill").font(.system(size: 8, weight: .bold))
                }
                Text(title).font(UI.small.weight(.medium))
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(on ? UI.ai.opacity(0.25) : UI.field))
            .overlay(Capsule().stroke(on ? UI.ai : UI.fieldBorder))
            .foregroundStyle(on ? UI.ai : UI.text)
        }
        .buttonStyle(.plain).cursor(.pointingHand).help(help)
    }
}
