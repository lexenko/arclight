import AppKit
import ArclightCore
import UniformTypeIdentifiers

extension EditorDocument {
    func importMoviePanel() {
        guard
            let source = FilePicker.files([.movie], message: "Score a movie. Its original audio will remain editable.")
                .first
        else { return }
        importMovie(source, includeAudio: true)
    }

    func importMovie(_ source: URL, includeAudio: Bool) {
        guard workspace == .motion else { flash("Switch to Motion to score a video"); return }
        runAssetJob("Importing video…", allowEmpty: true) { _, _, store in
            let movie = try await MovieAsset.load(source, assets: store.assetsURL, includeAudio: includeAudio)
            return (movie.video, movie)
        } apply: { doc, movie in
            doc.placeMovie(movie, name: source.deletingPathExtension().lastPathComponent)
        }
    }

    func placeMovie(_ movie: MovieAsset.Imported, name: String) {
        playing = false
        let replace =
            scene.nodes.isEmpty && scene.audio == nil && (scene.sounds ?? []).isEmpty && !scene.isDraft
            && (scene.markers ?? []).isEmpty
        if replace && !isEmptyWorkspace {
            let picture = movie.scene(id: scene.id, name: name)
            edit(grow: false) { s in
                s.name = name
                s.nodes = picture.nodes
                s.duration = picture.duration
                s.fps = picture.fps
                s.size = picture.size
                s.audio = picture.audio
            }
            time = 0
            workArea = nil
            zoomToFit(animated: false)
        } else {
            let id = "video-" + UUID().uuidString.lowercased()
            let picture = movie.scene(id: id, name: name)
            do {
                let saved = try store.save(scene: picture, summary: "Import video", source: .editor)
                refreshProject()
                switchTo(saved)
            } catch { flash(String(describing: error)); return }
        }
        libraryVersion += 1
        flash(
            movie.audio == nil
                ? "Video added · silent" : "Video added · mute the original audio in the timeline to rescore")
    }
}
