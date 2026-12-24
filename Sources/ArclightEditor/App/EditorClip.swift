import AVFoundation
import AppKit

/// Sample the real viewer and playhead together. Keep one offscreen window alive throughout a scrub.
enum EditorClip {
    static let width = 1920, height = 1200

    static func write(
        to url: URL, frames: Int, start: Double, end: Double, capture: (Double) -> NSImage?
    ) throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 18_000_000, AVVideoMaxKeyFrameIntervalKey: 10,
                    AVVideoAllowFrameReorderingKey: false,
                ] as [String: Any],
            ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            ])
        guard writer.canAdd(input) else { throw Failure.encode }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.encode }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure.encode }
        for index in 0..<frames {
            let deadline = Date().addingTimeInterval(5)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, Date() < deadline else { throw writer.error ?? Failure.encode }
                Offscreen.pump(0.005)
            }
            try autoreleasepool {
                let t = start + (end - start) * Double(index) / Double(frames - 1)
                var buffer: CVPixelBuffer?
                guard let image = capture(t)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
                else { throw Failure.capture }
                try draw(image, into: buffer)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 30))
                else { throw writer.error ?? Failure.encode }
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        guard done.wait(timeout: .now() + 5) == .success, writer.status == .completed else {
            throw writer.error ?? Failure.encode
        }
    }

    private enum Failure: Error { case encode, capture }

    private static func draw(_ image: CGImage, into buffer: CVPixelBuffer) throws {
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw Failure.capture }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
            let ctx = CGContext(
                data: base, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw Failure.capture }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
}
