import AVFoundation
import ArclightCore
import Foundation
import Observation

@Observable final class AssetAudioPreview {
    private(set) var playingURL: URL?
    private var messages: [URL: String] = [:]
    @ObservationIgnored private var token = 0
    private let backend: any AssetAudioPreviewBackend

    init(backend: any AssetAudioPreviewBackend = AVAudioPlayerPreviewBackend()) {
        self.backend = backend
    }

    deinit { backend.stop() }

    func isPlaying(_ url: URL) -> Bool { playingURL == Self.key(url) }

    func failure(for url: URL) -> String? { messages[Self.key(url)] }

    func toggle(_ url: URL) {
        if isPlaying(url) { stop() } else { play(url) }
    }

    func play(_ url: URL) {
        stop()
        let key = Self.key(url)
        messages.removeValue(forKey: key)
        let current = token
        playingURL = key
        do {
            try backend.start(url) { [weak self] result in
                self?.finish(key, token: current, result: result)
            }
        } catch {
            guard token == current else { return }
            backend.stop()
            playingURL = nil
            messages[key] = Self.message(for: error)
        }
    }

    func stop() {
        token &+= 1
        backend.stop()
        playingURL = nil
    }

    func stopIfPlaying(_ url: URL) {
        if isPlaying(url) { stop() }
    }

    private func finish(_ key: URL, token: Int, result: Result<Void, Error>) {
        guard token == self.token, playingURL == key else { return }
        playingURL = nil
        if case .failure(let error) = result { messages[key] = Self.message(for: error) }
    }

    private static func key(_ url: URL) -> URL { url.standardizedFileURL }

    private static func message(for error: Error) -> String {
        let text = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Couldn't play this file." : trimmed
    }
}

protocol AssetAudioPreviewBackend: AnyObject {
    func start(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) throws
    func stop()
}

enum AssetAudioPreviewError: LocalizedError, Equatable {
    case missingFile
    case emptyFile
    case unreadable(String)
    case playbackFailed
    case outputUnavailable

    var errorDescription: String? {
        switch self {
        case .missingFile: return "The file is missing from assets/."
        case .emptyFile: return "No playable audio in this file."
        case .unreadable(let name): return "Couldn't read \(name)."
        case .playbackFailed: return "Playback failed while decoding this file."
        case .outputUnavailable: return "Audio output is unavailable."
        }
    }
}

enum AssetAudioPreviewFiles {
    // AVAudioPlayer decodes common compressed assets itself; fall back to AudioFiles' AVAssetReader
    // path for containers it cannot open directly, rendering a temporary PCM preview copy.
    static func temporaryWAV(from url: URL) throws -> URL {
        let decoded: (samples: [Float], rate: Double)
        do {
            decoded = try AudioFiles.mono(url)
        } catch {
            throw AssetAudioPreviewError.unreadable(url.lastPathComponent)
        }
        guard !decoded.samples.isEmpty else { throw AssetAudioPreviewError.emptyFile }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-preview-\(UUID().uuidString).wav")
        do {
            try AudioFiles.writeWAV(decoded.samples, sampleRate: decoded.rate, to: out)
        } catch {
            try? FileManager.default.removeItem(at: out)
            throw AssetAudioPreviewError.unreadable(url.lastPathComponent)
        }
        return out
    }
}

final class AVAudioPlayerPreviewBackend: NSObject, AssetAudioPreviewBackend, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var onFinished: ((Result<Void, Error>) -> Void)?
    private var temporaryURL: URL?

    deinit { cleanup() }

    func start(_ url: URL, completion: @escaping (Result<Void, Error>) -> Void) throws {
        stop()
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AssetAudioPreviewError.missingFile
        }
        let p = try makePlayer(for: url)
        p.delegate = self
        player = p
        onFinished = completion
        guard p.play() else {
            stop()
            throw AssetAudioPreviewError.outputUnavailable
        }
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        onFinished = nil
        cleanup()
    }

    private func makePlayer(for url: URL) throws -> AVAudioPlayer {
        if let p = try? AVAudioPlayer(contentsOf: url), p.prepareToPlay() { return p }
        let wav = try AssetAudioPreviewFiles.temporaryWAV(from: url)
        temporaryURL = wav
        guard let p = try? AVAudioPlayer(contentsOf: wav), p.prepareToPlay() else {
            cleanup()
            throw AssetAudioPreviewError.unreadable(url.lastPathComponent)
        }
        return p
    }

    private func cleanup() {
        if let temporaryURL { try? FileManager.default.removeItem(at: temporaryURL) }
        temporaryURL = nil
    }

    private func finish(_ player: AVAudioPlayer, result: Result<Void, Error>) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.player === player else { return }
            self.player?.delegate = nil
            self.player = nil
            let completion = self.onFinished
            self.onFinished = nil
            self.cleanup()
            completion?(result)
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finish(player, result: flag ? .success(()) : .failure(AssetAudioPreviewError.playbackFailed))
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finish(player, result: .failure(error ?? AssetAudioPreviewError.playbackFailed))
    }
}
