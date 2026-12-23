import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized) struct ProjectEditingTests {
    @Test(arguments: [24.0, 25, 29.97, 30, 60]) func cutsBelongToIncomingFrame(fps: Double) throws {
        let scenes = (0..<80).map { Scene(id: "shot-\($0)", duration: Double($0 + 1) / 37) }
        let map = ProjectTimeline(scenes: scenes, fps: fps)
        for i in scenes.indices {
            let t = Double(map.starts[i]) / fps
            #expect(map.locate(seconds: t)?.index == i)
            #expect(map.locate(seconds: t)?.local == 0)
            if i > 0 { #expect(map.locate(seconds: t - 1 / fps)?.local == map.counts[i - 1] - 1) }
        }
        #expect(map.locate(seconds: map.duration)?.index == 79)
        #expect(map.locate(seconds: -1)?.index == 0)
        #expect(map.locate(seconds: .nan) == nil)
        #expect(ProjectTimeline(scenes: [], fps: fps).locate(frame: 0) == nil)
    }

    private func scene() throws -> Scene {
        var s = Scene(id: "a", duration: 4)
        s.nodes = [Node(id: "stamp", type: "shape")]
        s.audio = AudioRef(src: "voice.wav")
        return try SceneOps.apply(
            [
                ["op": "sound", "id": "music", "src": "bed.wav", "role": "music"],
                ["op": "sound", "id": "hit", "src": "tap.wav", "offset": 0.12, "follow": "stamp"],
            ], to: s
        ).scene
    }

    @Test func retimeThroughSceneOps() throws {
        var s = try scene()
        s = try SceneOps.apply([["op": "shift", "id": "stamp", "by": 0.2]], to: s).scene
        #expect(s.sound("hit")?.offset == 0.32)
        #expect(s.sound("music")?.offset == nil)
        #expect(s.audio?.offset == nil)
        s = try SceneOps.apply([["op": "remove", "id": "stamp"]], to: s).scene
        #expect(s.sound("hit")?.follow == nil)
        #expect(s.sound("hit")?.offset == 0.32)
        #expect(throws: ModelError.self) {
            _ = try SceneOps.apply([["op": "sound", "id": "hit", "follow": "gone"]], to: s)
        }
    }

    @Test(.requiresMetal) func editSixFramesAndReopen() throws {
        let p = try TempProject("timeline", scenes: [scene(), Scene(id: "b", duration: 3)])
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        doc.open(scene: "a")
        doc.selectedSound = "hit"
        doc.soloSound = "hit"
        #expect(doc.monitoredClips.map(\.src) == ["tap.wav"])
        doc.edit { $0.nodes[0].start = 6 / doc.fps }
        let expected = 0.12 + 6 / doc.fps
        #expect(doc.scene.sound("hit")?.offset == expected)
        doc.undo()
        #expect(doc.scene.sound("hit")?.offset == 0.12)
        doc.redo()
        doc.nudgeSound(-1)
        #expect(doc.scene.sound("hit")?.offset == expected - 1 / doc.fps)
        doc.undo()
        doc.saveNow()
        let disk = try ProjectStore(url: p.url)
        #expect(disk.scenes["a"]?.sound("hit")?.offset == expected)
        #expect(disk.scenes["a"]?.sound("hit")?.follow == "stamp")
        doc.showProject()
        let play = try #require(doc.overview)
        play.seek(3.9)
        play.mark(true)
        play.cut(true)
        #expect(play.active.id == "b")
        play.seek(4.5)
        play.mark(false)
        #expect(play.range?.contains(4) == true)
        #expect(doc.scene.id == "a")
        doc.closeProject(edit: true)
        #expect(doc.scene.id == "b")
        #expect(doc.time == 0.5)
    }
}

extension ProjectEditingTests {
    @Test(.requiresMetal) func movieRoundTripIncludesEditableAudioAndSeeksBackwards() async throws {
        let p = try TempProject("movie-import")
        defer { p.remove() }
        let source = p.url.appendingPathComponent("original.mp4")
        let assets = p.store.assetsURL
        let project = Project(name: "cuts", size: [160, 90], fps: 24)
        try await offPool {
            try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
            try AudioFiles.writeWAV(
                (0..<48000).map { Float(sin(Double($0) * 0.06) * 0.2) }, sampleRate: 48000,
                to: assets.appendingPathComponent("source.wav"))
            var red = Scene(id: "red", duration: 0.5)
            red.background = .value("#ff0000")
            red.audio = AudioRef(src: "source.wav")
            var blue = Scene(id: "blue", duration: 0.5)
            blue.background = .value("#0000ff")
            _ = try Exporter(renderer: Renderer()).export(
                scenes: [red, blue], project: project, assets: assets, to: source, options: ExportOptions())
        }
        let movie = try await MovieAsset.load(source, assets: assets, includeAudio: true)
        let scene = movie.scene(id: "movie", name: "Video")
        #expect(scene.size == [160, 90])
        #expect(scene.fps == 24)
        #expect(scene.audio != nil)
        let silent = try await MovieAsset.load(source, assets: assets, includeAudio: false)
        #expect(silent.audio == nil)
        try FileManager.default.removeItem(at: source)
        try await offPool {
            let renderer = try Renderer()
            for t in [0.0, 11.0 / 24, 0.5, 0.8, 0.15, 0.95] {
                let image = try renderer.image(scene: scene, project: project, assets: assets, time: t)
                let bytes = try #require(image.dataProvider?.data)
                let pixel = try #require(CFDataGetBytePtr(bytes))
                #expect(pixel[t < 0.5 ? 2 : 0] > 200)
                #expect(pixel[t < 0.5 ? 0 : 2] < 40)
            }
            let output = assets.deletingLastPathComponent().appendingPathComponent("scored.mp4")
            _ = try Exporter(renderer: renderer).export(
                scene: scene, project: project, assets: assets, to: output, options: ExportOptions())
            let audio = try Stereo.read(output)
            #expect(audio.l.prefix(22000).max() ?? 0 > 0.04)
            #expect(audio.l.suffix(15000).max() ?? 1 < 0.01)
        }
    }
}

extension ProjectEditingTests {
    @Test func trimsKeepTheOppositeEdgeAndCannotExtendPastSource() {
        var ref = AudioRef(src: "hit.wav")
        ref.offset = 2
        ref.trim = 0.5
        ref.length = 2
        func clip() -> AudioClip { AudioClip(ref, fileDuration: 5, sceneDuration: 10) }
        ref.trimEdge(of: clip(), leading: true, to: 2.25, fps: 24)
        #expect(ref.trim == 0.75 && clip().end == 4)
        ref.trimEdge(of: clip(), leading: true, to: 0, fps: 24)
        #expect(ref.trim == 0 && ref.offset == 1.5 && clip().end == 4)
        ref.trimEdge(of: clip(), leading: false, to: 100, fps: 24)
        #expect(ref.length == 5 && clip().end == 6.5)
        ref.trimEdge(of: clip(), leading: false, to: 0, fps: 24)
        #expect(ref.length == 1.0 / 24)
    }
}

extension ProjectEditingTests {
    @Test @MainActor func joinedPreviewIncludesTailAndRejectsStaleMix() async throws {
        let p = try TempProject("joined-monitor")
        defer { p.remove() }
        let folder = p.store.assetsURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("music.wav")
        let samples = (0..<48000).map { Float(sin(Double($0) * 0.08) * 0.1) }
        try AudioFiles.writeWAV(samples, sampleRate: 48000, to: source)
        var project = p.store.project
        project.fps = 30
        var music = AudioRef(src: "music.wav")
        music.role = "music"
        project.soundtrack = [music]
        project.soundTail = 0.2
        let cache = PlaybackCache()
        let scenes = [Scene(id: "a", duration: 0.3), Scene(id: "b", duration: 0.3)]
        func preview() throws -> ProjectPlayback {
            let play = try #require(
                ProjectPlayback(scenes: scenes, project: project, assets: folder, current: "a", time: 0))
            play.cache = cache
            return play
        }
        let a = try preview()
        await a.prepare()
        #expect(a.error == nil)
        #expect(abs(a.duration - 0.8) < 0.001)
        #expect(!a.peaks.isEmpty)
        a.seek(0.7)
        #expect(a.active.id == "b")
        a.close()
        let b = try preview()
        await b.prepare()
        #expect(a.peaks == b.peaks)
        b.close()
        try FileManager.default.removeItem(at: source)
        let missing = try preview()
        await missing.prepare()
        #expect(missing.error != nil)
        #expect(missing.peaks.isEmpty)
    }
}

extension ProjectEditingTests {
    @Test(.requiresMetal) func missingMovieFailsInsteadOfPublishingBlankFrames() async throws {
        try await offPool {
            let p = try TempProject("missing-movie")
            defer { p.remove() }
            let video = MovieAsset.Imported(video: "gone.mov", audio: nil, duration: 0.2, size: [160, 90], fps: 30)
            let scene = video.scene(id: "one", name: "Missing")
            let output = p.url.appendingPathComponent("movie.mp4")
            let renderer = try Renderer()
            #expect(throws: ModelError.self) {
                _ = try Exporter(renderer: renderer).export(
                    scene: scene, project: p.store.project, assets: p.store.assetsURL, to: output,
                    options: ExportOptions())
            }
            #expect(!FileManager.default.fileExists(atPath: output.path))
            try FileManager.default.createDirectory(at: p.store.assetsURL, withIntermediateDirectories: true)
            try Data("corrupt".utf8).write(to: p.store.assetsURL.appendingPathComponent("gone.mov"))
            #expect(throws: RenderError.self) {
                _ = try Exporter(renderer: renderer).export(
                    scene: scene, project: p.store.project, assets: p.store.assetsURL, to: output,
                    options: ExportOptions())
            }
            #expect(!FileManager.default.fileExists(atPath: output.path))
        }
    }

    @Test(.requiresMetal) func placeMovieInEmptyAndNonemptyProjects() throws {
        let p = try TempProject("blank-movie")
        defer { p.remove() }
        let doc = try EditorDocument(url: p.url)
        let video = MovieAsset.Imported(video: "video.mov", audio: nil, duration: 4, size: [160, 90], fps: 25)
        doc.placeMovie(video, name: "New")
        let first = doc.scene
        #expect(doc.scenes.count == 1)
        #expect(first.nodes.first?.props["src"] == .value("video.mov"))
        doc.placeMovie(video, name: "Other")
        #expect(doc.scenes.count == 2)
        #expect(doc.scenes.first == first)
    }

    @Test(.requiresMetal, arguments: [24.0, 25, 30, 60]) func decodedContactAcrossCut(fps: Double) async throws {
        try await offPool {
            let p = try TempProject("contact")
            defer { p.remove() }
            try FileManager.default.createDirectory(at: p.store.assetsURL, withIntermediateDirectories: true)
            let source = p.store.assetsURL.appendingPathComponent("contact.wav")
            let samples = (0..<6000).map { Float(0.45 * sin(0.11 * Double($0))) }
            try AudioFiles.writeWAV(samples, sampleRate: 48000, to: source)
            let a = Scene(id: "lead", duration: 0.327)
            var b = Scene(id: "hit", duration: 0.7)
            var hit = AudioRef(src: "contact.wav")
            hit.id = "contact"; hit.offset = 6 / fps
            b.sounds = [hit]
            var project = Project(name: "test", size: [160, 90], fps: fps)
            project.soundTail = 0.12
            let out = p.url.appendingPathComponent("contact.mp4")
            _ = try Exporter(renderer: Renderer()).export(
                scenes: [a, b], project: project, assets: p.store.assetsURL, to: out, options: ExportOptions())
            let result = try Stereo.read(out)
            let first = try #require(result.l.firstIndex { abs($0) > 0.04 })
            let expected = ((a.duration * fps).rounded(.up) + 6) / fps
            #expect(abs(Double(first) / Stereo.rate - expected) < 1 / fps)
        }
    }
}
