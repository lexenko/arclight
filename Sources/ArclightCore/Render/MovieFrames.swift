import AVFoundation
import MetalKit

public enum MovieAsset {
    public static func supports(_ url: URL) -> Bool {
        ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased())
    }

    public struct Imported: Sendable {
        public let video: String
        public let audio: String?
        public let duration: Double
        public let size: [Int]
        public let fps: Double

        public func scene(id: String, name: String) -> Scene {
            var s = Scene(id: id, duration: duration)
            s.name = name
            s.size = size
            s.fps = fps
            var layer = Node(
                id: "picture", type: "image",
                props: [
                    "src": .value(.string(video)), "width": .value(.number(Double(size[0]))),
                    "height": .value(.number(Double(size[1]))),
                    "x": .value(.number(Double(size[0]) / 2)), "y": .value(.number(Double(size[1]) / 2)),
                ])
            layer.name = name
            s.nodes = [layer]
            if let audio { s.audio = AudioRef(src: audio) }
            return s
        }
    }

    /// Decode sound into its own editable asset. The source movie remains intact.
    public static func load(_ source: URL, assets: URL, includeAudio: Bool) async throws -> Imported {
        guard source.isFileURL, supports(source) else { throw ModelError.invalid("Choose an MP4, M4V or MOV file.") }
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ModelError.invalid("No video track")
        }
        let duration = try await asset.load(.duration).seconds
        let fps = Double(try await track.load(.nominalFrameRate))
        let frame = try await FrameExtractor.image(source, at: 0)
        guard duration.isFinite, duration >= 0.04, duration <= 86400,
            frame.width <= SafeNumber.maxCanvas, frame.height <= SafeNumber.maxCanvas
        else {
            throw ModelError.invalid("Unsupported movie duration or frame size")
        }
        var audio: String?
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: temp) }
        if includeAudio, let sound = try await asset.loadTracks(withMediaType: .audio).first {
            let start = try await sound.load(.timeRange).start.seconds
            var pcm = try Stereo.read(AudioFiles.decodeAsset(source), source: source)
            if start > 0, start < duration {
                let padding = [Float](repeating: 0, count: Int((start * Stereo.rate).rounded()))
                pcm.l = padding + pcm.l; pcm.r = padding + pcm.r
            }
            try Task.checkCancellation()
            try SceneMix.write(pcm, to: temp)
        }
        try Task.checkCancellation()
        let video = try ProjectStore.installAsset(from: source, in: assets)
        if FileManager.default.fileExists(atPath: temp.path) {
            audio = try ProjectStore.installAsset(
                from: temp, in: assets, name: source.deletingPathExtension().lastPathComponent + "-original.wav")
        }
        return Imported(
            video: video, audio: audio, duration: duration, size: [frame.width, frame.height],
            fps: fps.isFinite && fps >= 1 && fps <= SafeNumber.maxFPS ? fps : 30)
    }
}

/// One sequential decoder per active movie. Keep just the current and next sample.
/// A backwards scrub or a long seek restarts the reader near the requested PTS.
final class MovieFrames {
    private let url: URL
    private let asset: AVURLAsset
    private let track: AVAssetTrack
    private let duration: Double
    private let rotated: Bool
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var next: CMSampleBuffer?
    private var current: MTLTexture?
    private var last = -1.0

    init?(_ url: URL) {
        self.url = url
        let asset = AVURLAsset(url: url)
        self.asset = asset
        guard
            let info = try? blocking({ () -> (AVAssetTrack, Double, Bool) in
                guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                    throw ModelError.invalid("No video")
                }
                return (
                    track, try await asset.load(.duration).seconds,
                    try await !track.load(.preferredTransform).isIdentity
                )
            })
        else { return nil }
        (track, duration, rotated) = info
    }

    private func reset(_ t: Double) throws {
        reader?.cancelReading()
        let r = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
        out.alwaysCopiesSampleData = false
        guard r.canAdd(out) else { throw RenderError.setup("Video decoder unavailable") }
        r.add(out)
        if t > 0.25 {
            r.timeRange = CMTimeRange(
                start: CMTime(seconds: t - 0.25, preferredTimescale: 60000), duration: .positiveInfinity)
        }
        guard r.startReading() else { throw RenderError.setup("Cannot read movie") }
        reader = r; output = out; current = nil
        next = out.copyNextSampleBuffer()
    }

    func texture(_ seconds: Double, loader: MTKTextureLoader) -> MTLTexture? {
        guard seconds.isFinite else { return nil }
        let t = max(0, min(seconds, duration - 0.0001))
        if t == last, let current { return current }
        if !rotated {
            do {
                if reader == nil || t < last || t - last > 0.5 { try reset(t) }
                var sample: CMSampleBuffer?
                while let buffer = next, buffer.presentationTimeStamp.seconds <= t + 0.00001 {
                    sample = buffer
                    next = output?.copyNextSampleBuffer()
                }
                if let pixel = sample?.imageBuffer {
                    current = copy(pixel, device: loader.device)
                }
                last = t
                if let current, reader?.status != .failed { return current }
            } catch { reader = nil }
        }
        let file = url
        guard let image = try? blocking({ try await FrameExtractor.image(file, at: t) }) else { return nil }
        last = t
        current = try? loader.newTexture(cgImage: image, options: [.SRGB: true])
        return current
    }

    private func copy(_ pixel: CVPixelBuffer, device: MTLDevice) -> MTLTexture? {
        let w = CVPixelBufferGetWidth(pixel), h = CVPixelBufferGetHeight(pixel)
        guard CVPixelBufferLockBaseAddress(pixel, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard let data = CVPixelBufferGetBaseAddress(pixel), let result = device.makeTexture(descriptor: descriptor)
        else { return nil }
        result.replace(
            region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixel))
        return result
    }
}

extension Renderer {
    func pictureTexture(_ n: EvalNode, assets: URL?) -> MTLTexture? {
        let src = n.str("src", "")
        let url = AssetPath.url(src, assets: assets)
        guard MovieAsset.supports(url) else { return texture(src: src, assets: assets) }
        let key = url.path + "#" + String(FileStamp.of(url.path))
        if movies[key] == nil {
            if movies.count >= 4 { movies.removeAll() }
            movies[key] = MovieFrames(url)
        }
        guard let texture = movies[key]?.texture(n.t, loader: textureLoader) else {
            missingMovie = url.lastPathComponent
            return nil
        }
        return texture
    }
}
