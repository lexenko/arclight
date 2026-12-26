import CoreGraphics
import CryptoKit
import Foundation

extension DirectorReview {
    public static func renderEvidence(
        sceneID: String, project: URL, directory: URL, request: DirectorRequest
    ) throws -> Evidence {
        let store = try ProjectStore(url: project)
        let scene = try store.scene(sceneID)
        let fps = scene.fps ?? store.project.fps
        let times = evidenceTimes(scene: scene, fps: fps)
        let (w, h) = store.project.size(for: scene)
        var images = try EvidenceRenderer(
            store: store, scene: scene, renderer: Renderer(), directory: directory, edge: Double(max(w, h)))
        let frames = try images.renderFrames(times)
        let audio = try reviewAudio(scene: scene, store: store)
        let sound = try images.renderSound(audio, fps: fps, frameCount: frames.paths.count)
        let audioState = AudioSceneState(roles: Set(audio.stems.map(\.role)), clipCount: audio.stems.count)
        let analysis = BriefPromise.extract(
            userTurns: request.userTurns, pickedWorlds: request.pickedWorlds, currentAudio: audioState,
            resolutionsByTurn: request.resolutionsByTurn, musicPreference: store.project.audioDirection?.music)
        var evidence = Evidence(
            sceneID: scene.id,
            revisions: [scene.id: scene.rev],
            fingerprint: Data(images.digest.finalize()),
            frameTimes: times,
            openingFrameCount: max(1, times.filter { $0 <= 3 }.count),
            framePaths: frames.paths,
            audioSheetPath: sound.sheet,
            mixReportText: sound.report,
            stems: audio.stems,
            textNodes: extractTextInventory(scene: scene),
            audioState: audioState,
            analysis: analysis,
            brief: request.brief,
            audioEvidenceMode: sound.sheet != nil
                ? "sheet+stats" : (audio.rendered == nil ? "inventory only" : "stats only"))
        evidence.passageSheetPath = sound.passage
        evidence.laterFramesPath = try images.laterGrid(frames.later, times: times)
        return evidence
    }

    private struct AudioSheets {
        var report: String
        var passage: String?
        var sheet: String?
    }

    private struct EvidenceRenderer {
        let store: ProjectStore
        let scene: Scene
        let renderer: Renderer
        let directory: URL
        let edge: Double
        var digest = SHA256()

        private func save(_ data: Data, named name: String) throws -> String {
            let url = directory.appendingPathComponent("director-\(name).jpg")
            try data.write(to: url)
            return url.path
        }

        /// A repair fingerprint covers the original frames, passage and audio in that order.
        /// The later-frame grid is a second layout of the same pictures for the cold read.
        private mutating func capture(_ image: CGImage?, named name: String, quality: Double = 0.9) throws -> String? {
            guard let image, let data = ContactSheet.jpeg(image, quality: quality) else { return nil }
            digest.update(data: data)
            return try save(data, named: name)
        }

        mutating func renderFrames(_ times: [Double]) throws -> (paths: [String], later: [CGImage]) {
            var paths: [String] = []
            var later: [CGImage] = []
            for (index, time) in times.enumerated() {
                try Task.checkCancellation()
                try autoreleasepool {
                    let image = try frame(at: time, maxEdge: 1024)
                    guard let path = try capture(image, named: String(index), quality: 0.91) else {
                        throw Failure.invalid
                    }
                    paths.append(path)
                    if time > 3 { later.append(ContactSheet.downscaled(image, maxEdge: 384)) }
                }
            }
            return (paths, later)
        }

        private func frame(at time: Double, maxEdge: Double) throws -> CGImage {
            try renderer.image(
                scene: scene, project: store.project, assets: store.assetsURL, time: time, scale: min(1, maxEdge / edge)
            )
        }

        func laterGrid(_ frames: [CGImage], times: [Double]) throws -> String? {
            guard !frames.isEmpty,
                let grid = try? ContactSheet.tile(
                    frames, labels: times.suffix(frames.count).map { String(format: "%.2fs", $0) }),
                let jpeg = ContactSheet.jpeg(grid, quality: 0.9)
            else { return nil }
            return try save(jpeg, named: "later")
        }

        mutating func renderSound(_ audio: ReviewAudio, fps: Double, frameCount: Int) throws -> AudioSheets {
            guard let rendered = audio.rendered else {
                return AudioSheets(report: "Long scene (\(Format.number(scene.duration))s): audio sheet omitted.")
            }
            var reportScene = scene
            if audio.masteredScene { reportScene.loudness = nil }
            var result = AudioSheets(report: MixReport.make(reportScene, rendered: rendered).text)
            let omitted = audio.stems.count - rendered.stems.count
            if omitted != 0 {
                result.report =
                    "Full mix includes all stems. Per-clip measurements omit \(omitted) project stems. Passage comparison unavailable.\n"
                    + result.report
            } else if let passage = ScorePassage.review(scene, fps: fps, rendered: rendered) {
                try Task.checkCancellation()
                let strip = try? ContactSheet.render(
                    renderer: renderer, scene: scene, project: store.project, assets: store.assetsURL,
                    times: passage.sampleTimes, scale: min(1, 320 / edge))
                result.passage = try capture(strip, named: "passage")
                if result.passage != nil {
                    result.report =
                        "Image #\(frameCount+1) is a timestamped passage strip. Check the movement between accents.\n"
                        + result.report
                }
                result.report = passage.text + "\n" + result.report
            }
            let mix =
                rendered.mix.count > 0
                ? rendered.mix
                : Stereo(count: max(1, Int((min(scene.duration, 10) * Stereo.rate).rounded())))
            let lanes = Self.lanes(rendered, stems: audio.stems, report: &result.report)
            let pictures = audio.stems.isEmpty ? [] : try pictureStrip(duration: mix.duration, report: &result.report)
            let marks = (scene.markers ?? []).map { (name: $0.name, t: $0.t) }
            let sheet = try? AudioSheet.render(
                mix, start: 0, lanes: lanes, marks: marks, phrases: rendered.speech, pictures: pictures)
            result.sheet = try capture(sheet, named: "audio-sheet")
            return result
        }

        private static func lanes(
            _ rendered: SceneMix.Rendered, stems: [StemSummary], report: inout String
        ) -> [AudioSheet.Lane] {
            var lanes: [AudioSheet.Lane] = rendered.stems.map { stem in
                let role = stem.ref.role ?? (stem.isReference ? "voice" : "sfx")
                var lane = AudioSheet.Lane(stem: stem)
                lane.label = "\(role):\(stem.id)"
                return lane
            }
            for stem in stems.dropFirst(lanes.count) {
                lanes.append(.init(label: "\(stem.role):\(stem.id)", from: stem.from, to: stem.to))
            }
            if lanes.count > AudioSheet.maxLanes {
                report +=
                    "\nAudio sheet shows \(AudioSheet.maxLanes) of \(lanes.count) lanes. See the full stem inventory."
                // Keep quieter roles visible in a dense orchestration.
                var seen = Set<String>()
                var first = [AudioSheet.Lane](), rest = [AudioSheet.Lane]()
                for (lane, stem) in zip(lanes, stems) {
                    if seen.insert(stem.role).inserted { first.append(lane) } else { rest.append(lane) }
                }
                lanes = first + rest
            }

            return lanes
        }

        // The sheet uses uniform time cells. Opening and ending samples are deliberately irregular.
        private func pictureStrip(duration: Double, report: inout String) throws -> [CGImage] {
            var pictures: [CGImage] = []
            for time in AudioSheet.pictureTimes(start: 0, duration: duration) {
                try Task.checkCancellation()
                guard let image = try? autoreleasepool(invoking: { try frame(at: time, maxEdge: 320) }) else {
                    report += "\nPicture strip unavailable. Use the individual timestamped frames."
                    return []
                }
                pictures.append(image)
            }
            return pictures
        }
    }
}
