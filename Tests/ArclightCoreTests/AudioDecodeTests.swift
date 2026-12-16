import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite(.serialized) struct AudioDecodeTests: Sendable {
    private func tempDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("arclight-decode-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func toneBuffer(
        seconds: Double, rate: Double = 44100, channels: AVAudioChannelCount = 2, amp: Float = 0.5,
        leftOnly: Bool = false
    ) -> AVAudioPCMBuffer {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
        let n = AVAudioFrameCount(seconds * rate)
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n)!
        buf.frameLength = n
        for i in 0..<Int(n) {
            let v = Float(sin(2 * .pi * 440 * Double(i) / rate)) * amp
            for c in 0..<Int(channels) { buf.floatChannelData![c][i] = leftOnly && c > 0 ? 0 : v }
        }
        return buf
    }

    private func writeBuffer(_ buffer: AVAudioPCMBuffer, to url: URL, settings: [String: Any]) throws {
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: buffer)
    }

    private func writeMovie(to url: URL, seconds: Double, audio: AVAudioPCMBuffer?, video: Bool) throws {
        let dir = url.deletingLastPathComponent()
        var source: URL?
        var track: AVAssetTrack?
        var audioAsset: AVURLAsset?
        var hint: CMFormatDescription?
        if let audio {
            let m4a = dir.appendingPathComponent(".src-\(UUID().uuidString).m4a")
            source = m4a
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: audio.format.sampleRate,
                AVNumberOfChannelsKey: audio.format.channelCount, AVEncoderBitRateKey: 128_000,
            ]
            try writeBuffer(audio, to: m4a, settings: settings)
            let asset = AVURLAsset(url: m4a)
            audioAsset = asset
            let t = try blocking { () -> AVAssetTrack in
                guard let t = try await asset.loadTracks(withMediaType: .audio).first else {
                    throw ImageAIError.failed("test source has no audio")
                }
                return t
            }
            track = t
            hint = try blocking { try await t.load(.formatDescriptions).first }
        }
        defer { if let source { try? FileManager.default.removeItem(at: source) } }

        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)
        var audioIn: AVAssetWriterInput?
        if track != nil {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
            a.expectsMediaDataInRealTime = false
            guard writer.canAdd(a) else { throw ImageAIError.failed("writer rejected audio") }
            writer.add(a)
            audioIn = a
        }
        var videoIn: AVAssetWriterInput?
        var adaptor: AVAssetWriterInputPixelBufferAdaptor?
        if video {
            let v = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
            v.expectsMediaDataInRealTime = false
            guard writer.canAdd(v) else { throw ImageAIError.failed("writer rejected video") }
            writer.add(v)
            videoIn = v
            adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: v,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
                ])
        }
        guard writer.startWriting() else { throw writer.error ?? ImageAIError.failed("writer start") }
        writer.startSession(atSourceTime: .zero)
        let deadline = Date().addingTimeInterval(10)
        if let track, let asset = audioAsset, let audioIn {
            let reader = try AVAssetReader(asset: asset)
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            guard reader.canAdd(out) else { throw ImageAIError.failed("reader rejected audio") }
            reader.add(out)
            guard reader.startReading() else { throw ImageAIError.failed("reader start") }
            while let sb = out.copyNextSampleBuffer() {
                while !audioIn.isReadyForMoreMediaData {
                    if writer.status == .failed || Date() > deadline {
                        throw writer.error ?? ImageAIError.failed("writer failed")
                    }
                    usleep(500)
                }
                guard audioIn.append(sb) else { throw writer.error ?? ImageAIError.failed("audio append") }
            }
            guard reader.status == .completed else { throw ImageAIError.failed("source read failed") }
            audioIn.markAsFinished()
        }
        if let videoIn, let adaptor {
            for i in 0..<max(2, Int(seconds * 10)) {
                while !videoIn.isReadyForMoreMediaData {
                    if writer.status == .failed || Date() > deadline {
                        throw writer.error ?? ImageAIError.failed("writer failed")
                    }
                    usleep(500)
                }
                var ref: CVPixelBuffer?
                CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32BGRA, nil, &ref)
                guard let pb = ref else { throw ImageAIError.failed("pixel buffer") }
                CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb) { memset(base, 0, CVPixelBufferGetDataSize(pb)) }
                CVPixelBufferUnlockBaseAddress(pb, [])
                guard adaptor.append(pb, withPresentationTime: CMTime(value: Int64(i) * 60, timescale: 600)) else {
                    throw writer.error ?? ImageAIError.failed("video append")
                }
            }
            videoIn.markAsFinished()
        }
        let done = DispatchSemaphore(value: 0)
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        writer.finishWriting { done.signal() }
        guard done.wait(timeout: .now() + 10) == .success else { throw ImageAIError.failed("movie writer timed out") }
        guard writer.status == .completed else { throw writer.error ?? ImageAIError.failed("movie write failed") }
    }

    @Test func movieAudioDecodesInsteadOfReturningEmpty() async throws {
        try await offPool { try self.movieAudioDecodesInsteadOfReturningEmptyBody() }
    }
    private func movieAudioDecodesInsteadOfReturningEmptyBody() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        for ext in ["mov", "mp4"] {
            let url = dir.appendingPathComponent("tone.\(ext)")
            try writeMovie(to: url, seconds: 1, audio: toneBuffer(seconds: 1), video: true)

            let buf = try AudioFiles.decodeAsset(url)
            #expect(buf.format.sampleRate == 44100 && buf.format.channelCount == 2)
            #expect(abs(Double(buf.frameLength) / 44100 - 1) < 0.15)
            let peak = (0..<Int(buf.frameLength)).map { abs(buf.floatChannelData![0][$0]) }.max() ?? 0
            #expect(abs(peak - 0.5) < 0.1)

            let (mono, rate) = try AudioFiles.mono(url)
            #expect(rate == 44100 && !mono.isEmpty)
            #expect(abs(Double(mono.count) / rate - 1) < 0.15)

            let r = try AudioAnalysis.analyze(url)
            #expect(abs(r.duration - 1) < 0.15 && r.peakDB > -12)

            let s = try Stereo.read(url)
            #expect(abs(s.duration - 1) < 0.15 && s.peak > 0.3)
        }
    }

    @Test func movieChannelsAndSampleRateArePreserved() async throws {
        try await offPool { try self.movieChannelsAndSampleRateArePreservedBody() }
    }
    private func movieChannelsAndSampleRateArePreservedBody() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("left.mov")
        try writeMovie(to: url, seconds: 1, audio: toneBuffer(seconds: 1, leftOnly: true), video: true)

        let s = try Stereo.read(url)
        #expect(abs(s.duration - 1) < 0.15)
        let lp = s.l.reduce(Float(0)) { max($0, abs($1)) }
        let rp = s.r.reduce(Float(0)) { max($0, abs($1)) }
        #expect(lp > 0.3 && rp < 0.02)

        let (mono, rate) = try AudioFiles.mono(url)
        #expect(rate == 44100)
        let peak = mono.reduce(Float(0)) { max($0, abs($1)) }
        #expect(abs(peak - 0.25) < 0.08)

        let (down, downRate) = try AudioFiles.mono(url, rate: 22050)
        #expect(downRate == 22050 && abs(Double(down.count) / 22050 - 1) < 0.15)
    }

    @Test func digitalSilenceIsStillValidAudio() async throws {
        try await offPool { try self.digitalSilenceIsStillValidAudioBody() }
    }
    private func digitalSilenceIsStillValidAudioBody() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("silence.wav")
        let zero = toneBuffer(seconds: 0.5, rate: 48000, amp: 0)
        try writeBuffer(zero, to: wav, settings: zero.format.settings)
        let (mono, rate) = try AudioFiles.mono(wav)
        #expect(rate == 48000 && mono.count == 24000 && mono.allSatisfy { $0 == 0 })
        let r = try AudioAnalysis.analyze(wav)
        #expect(abs(r.duration - 0.5) < 0.01 && r.peakDB == -120)
        let s = try Stereo.read(wav)
        #expect(s.count == 24000 && s.peak == 0)

        let mov = dir.appendingPathComponent("silence.mov")
        try writeMovie(to: mov, seconds: 1, audio: toneBuffer(seconds: 1, amp: 0), video: true)
        let buf = try AudioFiles.decodeAsset(mov)
        #expect(buf.frameLength > 0)
        let peak = (0..<Int(buf.frameLength)).map { abs(buf.floatChannelData![0][$0]) }.max() ?? 0
        #expect(peak < 1e-6)
        let silent = try AudioAnalysis.analyze(mov)
        #expect(silent.duration > 0.9 && silent.peakDB < -100)
    }

    @Test func emptyOrUnreadableAudioFailsExplicitly() async throws {
        try await offPool { try self.emptyOrUnreadableAudioFailsExplicitlyBody() }
    }
    private func emptyOrUnreadableAudioFailsExplicitlyBody() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let junk = dir.appendingPathComponent("junk.wav")
        try Data((0..<4096).map { _ in UInt8.random(in: 0...255) }).write(to: junk)
        let empty = dir.appendingPathComponent("empty.wav")
        try Data().write(to: empty)
        let videoOnly = dir.appendingPathComponent("video.mov")
        try writeMovie(to: videoOnly, seconds: 0.5, audio: nil, video: true)

        for url in [junk, empty, videoOnly] {
            #expect(throws: (any Error).self) { try AudioFiles.mono(url) }
            #expect(throws: (any Error).self) { try AudioAnalysis.analyze(url) }
            #expect(throws: (any Error).self) { try Stereo.read(url) }
        }
        #expect(throws: ImageAIError.failed("no audio track in 'video.mov'")) {
            try AudioFiles.decodeAsset(videoOnly)
        }
    }

    @Test func audioAnalyzeToolReadsMovieAudio() async throws {
        try await offPool { try self.audioAnalyzeToolReadsMovieAudioBody() }
    }
    private func audioAnalyzeToolReadsMovieAudioBody() throws {
        let project = try TempProject("decodetool")
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        try writeMovie(
            to: assets.appendingPathComponent("clip.mov"), seconds: 1, audio: toneBuffer(seconds: 1), video: true)
        let server = MCPServer(projectPath: project.url.path)
        let tool = try #require(server.tools.first { $0.name == "audio_analyze" })
        let out = try tool.run(["src": "clip.mov"]).compactMap { $0["text"]?.string }.joined(separator: "\n")
        let durationText = out.components(separatedBy: "duration ").dropFirst().first?.split(separator: "s").first
        let duration = try #require(durationText.flatMap { Double($0) })
        #expect(abs(duration - 1) < 0.15 && out.contains("character:"))
        #expect(!out.contains("-120 dBFS"))
    }

    @Test func mixCheckImageIsOptIn() async throws {
        try await offPool { try self.mixCheckImageIsOptInBody() }
    }
    private func mixCheckImageIsOptInBody() throws {
        var scene = Scene(id: "s", duration: 1)
        scene.audio = AudioRef(src: "voice.wav")
        let project = try TempProject("miximage", scenes: [scene])
        defer { project.remove() }
        let assets = project.store.assetsURL
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let fmt = AVAudioFormat(standardFormatWithSampleRate: Stereo.rate, channels: 2)!
        try writeBuffer(
            toneBuffer(seconds: 1, rate: Stereo.rate), to: assets.appendingPathComponent("voice.wav"),
            settings: fmt.settings)

        let server = MCPServer(projectPath: project.url.path)
        let tool = try #require(server.tools.first { $0.name == "mix_check" })
        let desc = tool.schema["properties"]?["image"]?["description"]?.string
        #expect(desc?.contains("default false") == true)
        func hasImage(_ args: [String: JSONValue]) throws -> Bool {
            try tool.run(args).contains { $0["type"]?.string == "image" }
        }
        let plain = try hasImage(["scene": "s"])
        let off = try hasImage(["scene": "s", "image": false])
        let on = try hasImage(["scene": "s", "image": true])
        #expect(!plain && !off && on)
    }
}
