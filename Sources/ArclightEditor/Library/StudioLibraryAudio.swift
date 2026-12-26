import AVFoundation
import ArclightCore
import Foundation
import Observation

enum StudioLibraryCatalog {
    static let families = SoundLibrary.familyCounts(SoundLibrary.localItems)

    // The editor filters substrings in display order. Keep display names and
    // families searchable without rebuilding the catalog for every keystroke.
    private static let entries = SoundLibrary.localItems.map { item in
        let family = SoundLibrary.family(of: item.id) ?? ""
        let text = ([item.id, displayName(item), item.title, family] + item.tags).joined(separator: " ").lowercased()
        return (item: item, family: family, text: text)
    }

    static func items(query: String, family: String) -> [SoundLibrary.Item] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return entries.compactMap { entry in
            guard family.isEmpty || entry.family == family else { return nil }
            return words.allSatisfy { entry.text.contains($0) } ? entry.item : nil
        }
    }

    static func file(_ item: SoundLibrary.Item) -> URL? {
        guard let url = URL(string: item.fileURL), url.isFileURL,
            FileManager.default.isReadableFile(atPath: url.path)
        else { return nil }
        return url
    }

    static func placementHint(_ doc: EditorDocument) -> String? {
        guard doc.canOpenSoundStudio, doc.target == .scene(doc.scene.id) else { return "Open a scene to add sounds." }
        // A paused scene can be building its next monitor mix in the background.
        // Adding a clip invalidates that mix through the usual scene watcher.
        guard !doc.playing else { return "Pause playback to add sounds." }
        guard doc.busy == nil else { return "Wait for the current task to finish." }
        guard doc.time >= 0, (doc.time * 1000).rounded() / 1000 < doc.scene.duration else {
            return "Move the playhead before the end."
        }
        return nil
    }

    static func add(_ id: String, to doc: EditorDocument) {
        if let hint = placementHint(doc) { doc.flash(hint); return }
        guard let item = SoundLibrary.localItems.first(where: { $0.id == id }), file(item) != nil else {
            doc.flash("Bundled sound is missing.")
            return
        }
        do {
            guard let name = try SoundLibrary.importBundled(id, store: doc.store)?.asset else {
                doc.flash("Bundled sound is missing.")
                return
            }
            doc.libraryVersion += 1
            let role: SoundStemRole = SoundLibrary.family(of: id) == "ambience" ? .ambience : .sfx
            doc.addSound(name, role: role)
            if !doc.soundStudio.active, let clip = doc.scene.sounds?.first(where: { $0.src == name }), let id = clip.id
            {
                doc.selectSoundClip(.sound(id: id))
            }
        } catch { doc.flash("Could not add sound. \(error.localizedDescription)") }
    }
}

protocol StudioLibraryPlayback: AssetAudioPreviewBackend {
    var level: Float { get set }
}

/// Bundled WAVs need only a single player. Gain belongs to this player alone.
final class StudioLibraryPlayer: NSObject, StudioLibraryPlayback, AVAudioPlayerDelegate {
    var level: Float = 0.35 { didSet { player?.volume = level } }
    private var player: AVAudioPlayer?
    private var completion: ((Result<Void, Error>) -> Void)?

    func start(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) throws {
        stop()
        let next = try AVAudioPlayer(contentsOf: url)
        next.volume = level
        next.delegate = self
        player = next
        self.completion = completion
        guard next.play() else { stop(); throw AssetAudioPreviewError.outputUnavailable }
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        completion = nil
    }

    private func finish(_ finished: AVAudioPlayer, result: Result<Void, Error>) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.player === finished else { return }
            let callback = self.completion
            self.stop()
            callback?(result)
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finish(player, result: flag ? .success(()) : .failure(AssetAudioPreviewError.playbackFailed))
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finish(player, result: .failure(error ?? AssetAudioPreviewError.playbackFailed))
    }
}

@Observable final class StudioLibraryAudition {
    private let player: any StudioLibraryPlayback
    let preview: AssetAudioPreview
    var level: Float { didSet { player.level = level } }

    init(player: any StudioLibraryPlayback = StudioLibraryPlayer()) {
        self.player = player
        level = player.level
        preview = AssetAudioPreview(backend: player)
    }
}
