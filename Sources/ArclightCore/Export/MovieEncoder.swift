import AVFoundation
import CoreVideo
import Foundation
import Metal

/// Owns the pixel-buffer pool and ordered GPU submissions for one silent movie.
/// The caller adds the soundtrack only after the video has been finalized.
struct MovieEncoder {
    private static let framesInFlight = 3
    private let plan: ExportPlan
    private let renderer: Renderer
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let timescale: CMTimeScale

    init(plan: ExportPlan, renderer: Renderer, url: URL) throws {
        self.plan = plan
        self.renderer = renderer
        timescale = CMTimeScale((plan.timeline.fps * 1000).rounded())
        guard timescale > 0 else { throw ModelError.invalid("fps is too small for a movie timebase") }
        let settings = try Self.videoSettings(plan)
        writer = try AVAssetWriter(outputURL: url, fileType: plan.options.format.fileType)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: plan.movieSize.width,
                kCVPixelBufferHeightKey as String: plan.movieSize.height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
        guard writer.canAdd(input) else { throw RenderError.setup("writer rejected video settings") }
        writer.add(input)
    }

    static func videoSettings(_ plan: ExportPlan) throws -> [String: Any] {
        let (w, h) = plan.movieSize
        guard w <= SafeNumber.maxCanvas, h <= SafeNumber.maxCanvas else {
            throw RenderError.setup("invalid texture dimensions \(w)×\(h)")
        }
        let fps = plan.timeline.fps
        let options = plan.options
        var settings: [String: Any] = [
            AVVideoCodecKey: options.format.codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        guard options.format != .prores else { return settings }
        let pixelsPerSec = Double(w * h) * fps
        let defaultMbps = pixelsPerSec * (options.format == .hevc ? 0.15 : 0.25) / 1e6
        let rate = try SafeNumber.int((options.bitrateMbps ?? defaultMbps) * 1e6, "bitrate (bps)", in: 1...Int.max)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: rate, AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: Int(fps * 2),
        ]
        if options.format == .mp4 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        settings[AVVideoCompressionPropertiesKey] = compression
        return settings
    }

    private struct PendingFrame {
        let index: Int
        let command: MTLCommandBuffer
        let pixels: CVPixelBuffer
        // Retain the mapping until Metal has finished using the pixel buffer.
        let texture: CVMetalTexture
    }

    private func timestamp(_ frame: Int) -> CMTime {
        CMTime(value: Int64(frame) * 1000, timescale: timescale)
    }

    func write(assets: URL?, isCancelled: () -> Bool, progress: ((Int, Int) -> Void)?) throws {
        let frames = plan.timeline.frames
        try writer.writeMovie(endingAt: timestamp(frames)) {
            var cacheRef: CVMetalTextureCache?
            CVMetalTextureCacheCreate(nil, nil, renderer.device, nil, &cacheRef)
            guard let cache = cacheRef else { throw RenderError.setup("texture cache") }
            let targets = try renderer.makeTargets(width: plan.movieSize.width, height: plan.movieSize.height)
            var pending: [PendingFrame] = []
            defer { for frame in pending { frame.command.waitUntilCompleted() } }

            func writeOldest() throws {
                let frame = pending.removeFirst()
                try append(frame, isCancelled: isCancelled)
                progress?(frame.index + 1, frames)
            }
            for index in 0..<frames {
                if isCancelled() { throw CancellationError() }
                if pending.count >= Self.framesInFlight { try writeOldest() }
                pending.append(try submit(index, assets: assets, targets: targets, cache: cache))
            }
            while !pending.isEmpty { try writeOldest() }
            input.markAsFinished()
        }
    }

    private func submit(
        _ index: Int, assets: URL?, targets: RenderTargets, cache: CVMetalTextureCache
    ) throws -> PendingFrame {
        guard let pool = adaptor.pixelBufferPool else {
            throw writer.error ?? RenderError.setup("no pixel buffer pool")
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { throw RenderError.setup("pixel buffer") }
        let (w, h) = plan.movieSize
        var mapping: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, Renderer.outFormat, w, h, 0, &mapping)
        guard let mapping, let texture = CVMetalTextureGetTexture(mapping),
            let command = renderer.queue.makeCommandBuffer()
        else { throw RenderError.setup("metal texture from pixel buffer") }
        let frame = plan.frame(index)
        renderer.encode(
            scene: frame.scene, project: plan.project, assets: assets, time: frame.time, scale: frame.scale,
            transparent: plan.transparent, commandBuffer: command, targets: targets, output: texture)
        if let movie = renderer.missingMovie {
            throw RenderError.setup("Cannot decode movie \(movie) in \(frame.scene.id) at frame \(frame.local)")
        }
        command.commit()
        return PendingFrame(index: index, command: command, pixels: buffer, texture: mapping)
    }

    private func append(_ frame: PendingFrame, isCancelled: () -> Bool) throws {
        frame.command.waitUntilCompleted()
        if let error = frame.command.error { throw RenderError.setup("\(error)") }
        if plan.transparent {
            CVBufferSetAttachment(
                frame.pixels, kCVImageBufferAlphaChannelModeKey, kCVImageBufferAlphaChannelMode_PremultipliedAlpha,
                .shouldPropagate)
        }
        while !input.isReadyForMoreMediaData {
            if isCancelled() { throw CancellationError() }
            if writer.status != .writing { throw writer.error ?? RenderError.setup("writer failed") }
            usleep(500)
        }
        guard adaptor.append(frame.pixels, withPresentationTime: timestamp(frame.index)) else {
            throw writer.error ?? RenderError.setup("append failed at frame \(frame.index)")
        }
    }
}
