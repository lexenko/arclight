import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

private enum FakePreviewError: LocalizedError {
    case codec

    var errorDescription: String? { "test codec failed" }
}

private final class FakePreviewBackend: AssetAudioPreviewBackend {
    var started: [URL] = []
    var stopCount = 0
    var startError: Error?
    var completions: [(Result<Void, Error>) -> Void] = []

    func start(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) throws {
        started.append(url)
        if let startError { throw startError }
        completions.append(completion)
    }

    func stop() { stopCount += 1 }
}

@Suite(.serialized) struct AssetAudioPreviewTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func audioURLs() -> (URL, URL) {
        (URL(fileURLWithPath: "/tmp/arclight-one.wav"), URL(fileURLWithPath: "/tmp/arclight-two.wav"))
    }

    @Test func onlyOnePreviewPlaysAndStaleCompletionIsIgnored() throws {
        let (a, b) = audioURLs()
        let backend = FakePreviewBackend()
        let preview = AssetAudioPreview(backend: backend)
        preview.toggle(a)
        #expect(preview.isPlaying(a) && !preview.isPlaying(b))
        #expect(backend.started == [a])
        let first = try #require(backend.completions.first)
        let stops = backend.stopCount
        preview.toggle(b)
        #expect(preview.isPlaying(b) && !preview.isPlaying(a))
        #expect(backend.started == [a, b])
        #expect(backend.stopCount > stops)
        first(.success(()))
        #expect(preview.isPlaying(b))
        let second = try #require(backend.completions.last)
        second(.success(()))
        #expect(preview.playingURL == nil)
    }

    @Test func stopInvalidatesCompletionAndStopIfPlayingOnlyStopsItsRow() throws {
        let (a, b) = audioURLs()
        let backend = FakePreviewBackend()
        let preview = AssetAudioPreview(backend: backend)
        preview.toggle(a)
        let completion = try #require(backend.completions.first)
        preview.stopIfPlaying(b)
        #expect(preview.isPlaying(a))
        preview.stopIfPlaying(a)
        #expect(preview.playingURL == nil)
        completion(.failure(FakePreviewError.codec))
        #expect(preview.failure(for: a) == nil)
        #expect(!preview.isPlaying(a))
    }

    @Test func failureIsVisibleAndRetryClearsIt() throws {
        let (a, b) = audioURLs()
        let backend = FakePreviewBackend()
        backend.startError = FakePreviewError.codec
        let preview = AssetAudioPreview(backend: backend)
        preview.toggle(a)
        #expect(preview.playingURL == nil)
        #expect(preview.failure(for: a) == "test codec failed")
        #expect(preview.failure(for: b) == nil)
        #expect(backend.completions.isEmpty)
        backend.startError = nil
        preview.toggle(a)
        #expect(preview.isPlaying(a))
        #expect(preview.failure(for: a) == nil)
        let completion = try #require(backend.completions.last)
        completion(.failure(FakePreviewError.codec))
        #expect(preview.playingURL == nil)
        #expect(preview.failure(for: a) == "test codec failed")
    }

    @Test func previewDoesNotMutateSceneOrProjectFiles() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = try LibraryModel.createProject(
            in: dir, name: "Preview", size: (1920, 1080), fps: 30, template: nil)
        let sceneURL = project.appendingPathComponent(ProjectLayout.scenes).appendingPathComponent("scene-1.json")
        let before = try Data(contentsOf: sceneURL)
        let asset = project.appendingPathComponent(ProjectLayout.assets).appendingPathComponent("music.m4a")
        let backend = FakePreviewBackend()
        let preview = AssetAudioPreview(backend: backend)
        preview.toggle(asset)
        #expect(preview.isPlaying(asset))
        preview.stop()
        #expect(try Data(contentsOf: sceneURL) == before)
        let store = try ProjectStore(url: project)
        let scene = try #require(store.orderedScenes.first)
        #expect(scene.audio == nil && (scene.sounds ?? []).isEmpty)
    }

    @Test func compressedM4ADecodesToTemporaryPCM() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let m4a = dir.appendingPathComponent("tone.m4a")
        try writeCompressedTone(to: m4a)
        #expect(AudioFiles.sniff(try Data(contentsOf: m4a)) == "m4a")
        let wav = try AssetAudioPreviewFiles.temporaryWAV(from: m4a)
        defer { try? FileManager.default.removeItem(at: wav) }
        let info = try #require(SceneAudio.info(wav))
        #expect(info.duration > 0.25 && info.duration < 0.75)
        #expect(info.sampleRate > 0 && info.channels == 1)
    }

    @Test func unreadableCompressedFileReportsVisibleFailure() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let bad = dir.appendingPathComponent("broken.m4a")
        try Data("not audio".utf8).write(to: bad)
        do {
            _ = try AssetAudioPreviewFiles.temporaryWAV(from: bad)
            Issue.record("expected unreadable compressed file to throw")
        } catch {
            #expect((error as? AssetAudioPreviewError)?.errorDescription == "Couldn't read broken.m4a.")
        }
    }

    private func writeCompressedTone(to url: URL, seconds: Double = 0.4, rate: Double = 44100) throws {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let frames = AVAudioFrameCount(seconds * rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let v = Float(sin(2 * .pi * 440 * Double(i) / rate)) * 0.4
            buffer.floatChannelData![0][i] = v
            buffer.floatChannelData![1][i] = v
        }
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000,
            ])
        try file.write(from: buffer)
    }
}
