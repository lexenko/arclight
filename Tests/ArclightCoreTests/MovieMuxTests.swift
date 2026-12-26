import AVFoundation
import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized)
struct MovieMuxTests {
    private func withMovie(_ body: (URL, URL, AudioRef) throws -> Void) throws {
        let project = try TempProject("movie-mux")
        defer { project.remove() }
        let root = project.url
        try tone(root.appendingPathComponent("tone.wav"), seconds: 0.4)
        let video = root.appendingPathComponent("silent.mp4")
        _ = try Exporter(renderer: Renderer()).export(
            scene: Scene(id: "clip", duration: 0.4), project: Project(name: "mux", size: [160, 90]),
            assets: root, to: video, options: ExportOptions())
        try body(root, video, AudioRef(src: "tone.wav"))
    }

    @Test(.requiresMetal) func destinationDirectoryAndContentsSurviveFailedMux() throws {
        try withMovie { root, video, audio in
            let directory = root.appendingPathComponent("existing.mp4")
            let fm = FileManager.default
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
            let sentinel = directory.appendingPathComponent("keep")
            try Data([42]).write(to: sentinel)
            let names = try fm.contentsOfDirectory(atPath: root.path).sorted()
            #expect(throws: (any Error).self) {
                try SceneAudio.mux(
                    video: video, audio: audio, assets: root, sceneDuration: 0.4, output: directory, fileType: .mp4)
            }
            #expect(try fm.contentsOfDirectory(atPath: root.path).sorted() == names)
            #expect((try? Data(contentsOf: sentinel)) == Data([42]))
        }
    }

    @Test(.requiresMetal) func missingAndOutOfRangeAudioKeepEarlierResult() throws {
        try withMovie { root, video, audio in
            let previous = root.appendingPathComponent("keep.mp4")
            try Data([1, 2, 3]).write(to: previous)
            var late = audio
            late.offset = 1.5
            let added = try SceneAudio.mux(
                video: video, clips: [late], assets: root, sceneDuration: 0.4, output: previous, fileType: .mp4)
            #expect(!added)
            #expect(try Data(contentsOf: previous) == Data([1, 2, 3]))
            #expect(throws: (any Error).self) {
                try SceneAudio.mux(
                    video: video, clips: [audio, AudioRef(src: "missing.wav")], assets: root,
                    sceneDuration: 0.4, output: previous, fileType: .mp4)
            }
            #expect(try Data(contentsOf: previous) == Data([1, 2, 3]))
        }
    }

    @Test(.requiresMetal) func replacesTheSourceOnlyAfterReadingItsLastFrame() throws {
        try withMovie { root, video, audio in
            let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
            try SceneAudio.mux(
                video: video, audio: audio, assets: root, sceneDuration: 0.4, output: video, fileType: .mp4)
            let asset = AVURLAsset(url: video)
            let (tracks, duration) = try blocking {
                (try await asset.load(.tracks).count, try await asset.load(.duration).seconds)
            }
            #expect(tracks == 2)
            #expect(abs(duration - 0.4) < 0.04)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == names)
        }
    }
}
