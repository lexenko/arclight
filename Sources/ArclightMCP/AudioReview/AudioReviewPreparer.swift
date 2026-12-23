import AVFoundation
import ArclightCore
import CryptoKit
import Foundation

enum AudioReviewSource {
    case asset(String)
    case scene(String)

    func prepare(in store: ProjectStore, start: Double, duration: Double) throws -> AudioReviewClip {
        switch self {
        case .asset(let name):
            let url = try AudioReviewPreparer.assetURL(name, store: store)
            return try AudioReviewPreparer.prepareAsset(url: url, src: name, start: start, duration: duration)
        case .scene(let id):
            return try AudioReviewPreparer.prepareScene(
                store.scene(id), store: store, start: start, duration: duration)
        }
    }
}

struct AudioReviewClip: Sendable {
    let sourceLabel: String
    let sourceDuration: Double
    let start: Double
    let requestedDuration: Double
    let duration: Double
    let sampleCount: Int
    let wav: Data
    let sha256: String

    var end: Double { start + duration }
    var clipped: Bool { duration + 1e-6 < requestedDuration }
}

enum AudioReviewPreparer {
    static let maximumDuration = 15.0
    static let sampleRate = 16_000.0
    static let maximumSamples = Int(maximumDuration * sampleRate)
    static let maximumWAVBytes = maximumSamples * 2 + 4096

    struct Window {
        let start: Double
        let requestedDuration: Double
        let duration: Double
    }

    static func assetURL(_ src: String, store: ProjectStore) throws -> URL {
        guard !src.isEmpty, !src.contains("://"), !src.hasPrefix("/"), !src.hasPrefix("~"),
            !src.contains("\0")
        else {
            throw ToolError("src must be an audio file inside assets/, not a path or URL")
        }
        let parts = src.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            throw ToolError("src must stay inside assets/")
        }
        let assets = store.assetsURL
        let candidate = assets.appendingPathComponent(src)
        let resolved = URL(fileURLWithPath: PathGuard.resolvedPath(candidate))
        guard PathGuard.isInside(assets, root: store.url), PathGuard.isInside(candidate, root: assets),
            PathGuard.isInside(resolved, root: assets)
        else {
            throw ToolError("src '\(src)' must stay inside assets/")
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else {
            throw ToolError("'\(src)' not found in assets/")
        }
        guard AudioFiles.readable.contains(resolved.pathExtension.lowercased()) else {
            throw ToolError("'\(src)' isn't a supported audio file (wav, mp3, m4a, aac, aif, aiff, caf, flac)")
        }
        return resolved
    }

    static func validateWindow(
        start: Double, duration: Double, sourceDuration: Double, sourceLabel: String
    ) throws -> Window {
        guard start.isFinite, start >= 0 else {
            throw ToolError("start must be a finite number of seconds >= 0")
        }
        guard duration.isFinite, duration > 0 else {
            throw ToolError("duration must be a finite number of seconds above 0")
        }
        guard duration <= maximumDuration else {
            throw ToolError("duration must be at most \(Format.number(maximumDuration)) seconds")
        }
        guard sourceDuration.isFinite, sourceDuration > 0 else {
            throw ToolError("\(sourceLabel) has no readable audio")
        }
        guard start < sourceDuration else {
            throw ToolError(
                "start \(Format.number(start))s is past the end of \(sourceLabel) (\(Format.number(sourceDuration))s)"
            )
        }
        let actual = min(duration, sourceDuration - start)
        guard actual > 0 else {
            throw ToolError("no audio in \(sourceLabel) at \(Format.number(start))s")
        }
        return Window(start: start, requestedDuration: duration, duration: actual)
    }

    static func prepareAsset(url: URL, src: String, start: Double, duration: Double) throws -> AudioReviewClip {
        let label = "asset \"\(src)\""
        if let file = try? AVAudioFile(forReading: url), file.length > 0, file.processingFormat.sampleRate > 0 {
            let format = file.processingFormat
            let total = Double(file.length) / format.sampleRate
            let window = try validateWindow(
                start: start, duration: duration, sourceDuration: total, sourceLabel: label)
            let startFrame = AVAudioFramePosition((window.start * format.sampleRate).rounded(.down))
            let endFrame = min(
                file.length,
                AVAudioFramePosition(ceil((window.start + window.duration) * format.sampleRate)))
            let frameCount = endFrame - startFrame
            guard frameCount > 0, frameCount <= AVAudioFramePosition(AVAudioFrameCount.max) else {
                throw ToolError("no audio samples in \(label) at \(Format.number(window.start))s")
            }
            if startFrame > 0 {
                // Read forward for FLAC. Seeking inside a short stream can abort AVAudioFile.
                if file.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatFLAC {
                    guard let scratch = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else {
                        throw ToolError("couldn't allocate a decoder buffer")
                    }
                    var remaining = startFrame
                    while remaining > 0 {
                        try file.read(into: scratch, frameCount: AVAudioFrameCount(min(16384, remaining)))
                        guard scratch.frameLength > 0 else { throw ToolError("unexpected end of audio") }
                        remaining -= AVAudioFramePosition(scratch.frameLength)
                    }
                } else {
                    file.framePosition = startFrame
                }
            }
            guard
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))
            else {
                throw ToolError("couldn't allocate an audio buffer for \(label)")
            }
            do {
                try file.read(into: buffer, frameCount: AVAudioFrameCount(frameCount))
            } catch {
                throw ToolError("couldn't read '\(src)': \(error)")
            }
            let mono = try monoFrom(buffer)
            let resampled = try resampleMono(
                mono.samples, from: mono.rate, to: sampleRate, maxSamples: maximumSamples)
            return try makeClip(
                window: window, sourceLabel: label, sourceDuration: total, samples: resampled)
        }
        let stereo: Stereo
        do {
            stereo = try Stereo.read(url)
        } catch {
            throw ToolError("'\(src)' isn't readable audio: \(error)")
        }
        let total = stereo.duration
        let window = try validateWindow(
            start: start, duration: duration, sourceDuration: total, sourceLabel: label)
        let part = try slice(stereo: stereo, window: window, label: label)
        let resampled = try resampleMono(
            part.mono, from: Stereo.rate, to: sampleRate, maxSamples: maximumSamples)
        return try makeClip(
            window: window, sourceLabel: label, sourceDuration: total, samples: resampled)
    }

    static func prepareScene(
        _ scene: Scene, store s: ProjectStore, start: Double, duration: Double
    ) throws -> AudioReviewClip {
        try validateSceneSources(scene, store: s)
        return try renderScene(scene, assets: s.assetsURL, start: start, duration: duration)
    }

    static func renderScene(_ scene: Scene, assets: URL, start: Double, duration: Double) throws -> AudioReviewClip {
        let mix = try sceneMaster(scene, assets: assets)
        return try excerpt(mix, label: "scene \"\(scene.id)\" mix", start: start, duration: duration)
    }

    static func sceneMaster(_ scene: Scene, assets: URL) throws -> Stereo {
        let rendered = SceneMix.render(scene, assets: assets)
        guard rendered.missing.isEmpty else {
            throw ToolError(
                "scene '\(scene.id)' audio is incomplete — files not found: \(rendered.missing.joined(separator: ", "))"
            )
        }
        guard !rendered.stems.isEmpty else {
            throw ToolError("scene '\(scene.id)' has no audible audio to review")
        }
        return SceneMix.master(rendered.mix, loudness: scene.loudness)
    }

    static func excerpt(_ mix: Stereo, label: String, start: Double, duration: Double) throws -> AudioReviewClip {
        let window = try validateWindow(
            start: start, duration: duration, sourceDuration: mix.duration, sourceLabel: label)
        let i0 = max(0, Int((window.start * Stereo.rate).rounded(.down)))
        let i1 = min(mix.count, Int(((window.start + window.duration) * Stereo.rate).rounded(.up)))
        guard i1 > i0 else {
            throw ToolError("no audio in \(label) at \(Format.number(window.start))s")
        }
        let part = Stereo(l: Array(mix.l[i0..<i1]), r: Array(mix.r[i0..<i1]))
        let resampled = try resampleMono(
            part.mono, from: Stereo.rate, to: sampleRate, maxSamples: maximumSamples)
        return try makeClip(
            window: window, sourceLabel: label, sourceDuration: mix.duration, samples: resampled)
    }

    static func validateSceneSources(_ scene: Scene, store s: ProjectStore) throws {
        let refs = scene.audibleClips
        for ref in refs {
            let src = ref.src
            guard !src.contains("://"), !src.hasPrefix("/"), !src.hasPrefix("~") else {
                throw ToolError("scene '\(scene.id)' audio '\(src)' must be a file inside assets/, not a path or URL")
            }
            let candidate = s.assetsURL.appendingPathComponent(src)
            let resolved = URL(fileURLWithPath: PathGuard.resolvedPath(candidate))
            guard PathGuard.isInside(s.assetsURL, root: s.url), PathGuard.isInside(candidate, root: s.assetsURL),
                PathGuard.isInside(resolved, root: s.assetsURL)
            else {
                throw ToolError("scene '\(scene.id)' audio '\(src)' must stay inside assets/")
            }
        }
    }

    private static func slice(stereo: Stereo, window: Window, label: String) throws -> Stereo {
        guard stereo.count > 0 else { throw ToolError("\(label) has no audio samples") }
        let i0 = max(0, Int((window.start * Stereo.rate).rounded(.down)))
        let i1 = min(stereo.count, Int(((window.start + window.duration) * Stereo.rate).rounded(.up)))
        guard i1 > i0 else {
            throw ToolError("no audio samples in \(label) at \(Format.number(window.start))s")
        }
        return Stereo(l: Array(stereo.l[i0..<i1]), r: Array(stereo.r[i0..<i1]))
    }

    private static func monoFrom(_ buffer: AVAudioPCMBuffer) throws -> (samples: [Float], rate: Double) {
        let format = buffer.format
        let count = Int(buffer.frameLength)
        let channels = Int(format.channelCount)
        guard count > 0, channels > 0, let data = buffer.floatChannelData else {
            throw ToolError("no decodable audio samples in the requested window")
        }
        var mono = [Float](repeating: 0, count: count)
        let scale = 1 / Float(channels)
        for c in 0..<channels {
            let channel = data[c]
            for i in 0..<count { mono[i] += channel[i] * scale }
        }
        return (mono, format.sampleRate)
    }

    private static func resampleMono(
        _ samples: [Float], from sourceRate: Double, to targetRate: Double, maxSamples: Int
    ) throws -> [Float] {
        guard sourceRate > 0, targetRate > 0 else { throw ToolError("invalid audio sample rate") }
        guard !samples.isEmpty else { return [] }
        if abs(sourceRate - targetRate) < 0.001 {
            return Array(samples.prefix(maxSamples))
        }
        guard let sourceFormat = AVAudioFormat(standardFormatWithSampleRate: sourceRate, channels: 1),
            let targetFormat = AVAudioFormat(standardFormatWithSampleRate: targetRate, channels: 1),
            let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(samples.count)),
            let converter = AVAudioConverter(from: sourceFormat, to: targetFormat)
        else {
            throw ToolError("couldn't configure audio resampling for audio_review")
        }
        source.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { pointer in
            source.floatChannelData![0].update(from: pointer.baseAddress!, count: samples.count)
        }
        let expected = max(1, Int((Double(samples.count) * targetRate / sourceRate).rounded()))
        let capacity = AVAudioFrameCount(min(max(maxSamples, 1), expected) + 4096)
        guard let target = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            throw ToolError("couldn't allocate an audio buffer for audio_review")
        }
        var fed = false
        var conversionError: NSError?
        let status = converter.convert(to: target, error: &conversionError) { _, outputStatus in
            if fed {
                outputStatus.pointee = .endOfStream
                return nil
            }
            fed = true
            outputStatus.pointee = .haveData
            return source
        }
        guard status != .error else {
            throw ToolError(
                "audio resampling failed: \(conversionError?.localizedDescription ?? "unknown error")")
        }
        let count = Int(target.frameLength)
        guard count > 0, let data = target.floatChannelData else {
            throw ToolError("audio resampling produced no samples")
        }
        let limit = min(count, min(maxSamples, expected))
        return Array(UnsafeBufferPointer(start: data[0], count: limit))
    }

    private static func makeClip(
        window: Window, sourceLabel: String, sourceDuration: Double, samples: [Float]
    ) throws -> AudioReviewClip {
        let limited = Array(samples.prefix(maximumSamples))
        guard !limited.isEmpty else { throw ToolError("no audio in the requested window") }
        let clean = limited.map { value -> Float in
            value.isFinite ? max(-1, min(1, value)) : 0
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-audio-review-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try AudioFiles.writeWAV(clean, sampleRate: sampleRate, to: temp)
        } catch {
            throw ToolError("couldn't encode the audio_review WAV: \(error)")
        }
        let wav = try Data(contentsOf: temp)
        guard wav.count <= maximumWAVBytes else {
            throw ToolError("audio_review WAV exceeds the bounded upload limit")
        }
        let digest = SHA256.hash(data: wav).map { String(format: "%02x", Int($0)) }.joined()
        return AudioReviewClip(
            sourceLabel: sourceLabel, sourceDuration: sourceDuration, start: window.start,
            requestedDuration: window.requestedDuration, duration: window.duration, sampleCount: clean.count,
            wav: wav, sha256: digest)
    }
}
