import ArclightCore
import CoreGraphics
import Foundation

/// A crop helps with detail, but does not establish what the whole frame looks like.
/// Track successful full-frame samples independently of any detail inspections.
struct DraftReview {
    let revision: Int
    private var sheets: [[Double]] = []
    private(set) var inspected = false

    mutating func record(_ times: [Double]) {
        inspected = true
        guard !times.isEmpty else { return }
        sheets.append(times)
        if sheets.count > 32 { sheets.removeFirst() }
    }

    func covers(_ times: [Double], together: Bool) -> Bool {
        if !together {
            return times.allSatisfy { time in sheets.contains { $0.contains { abs($0 - time) < 0.000001 } } }
        }
        // The reviewer must see the proposed cuts in order. Extra samples are fine.
        return sheets.contains { sheet in
            var pending = times[...]
            for sample in sheet {
                if let next = pending.first, abs(next - sample) < 0.000001 { pending = pending.dropFirst() }
            }
            return pending.isEmpty
        }
    }

    /// Compare downsampled pixels, including artwork contained inside bitmaps.
    /// This is a framing clue for the model, never a verdict on a style or a hold.
    static func compositionHint(_ images: [CGImage]) -> String? {
        guard images.count >= 3 else { return nil }
        let w = 24, h = 16, count = w * h
        guard
            let context = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return nil }
        context.interpolationQuality = .high
        context.setBlendMode(.copy)
        defer { withExtendedLifetime(context) {} }
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 4 * count)
        // Compare neighbours so one different shot doesn't hide a recurring layout.
        // Allow small differences from grain and rasterisation.
        var previous: [UInt8] = []
        var fixed = 0
        for image in images {
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            if !previous.isEmpty {
                for start in stride(from: 0, to: pixels.count, by: 4) {
                    if (start..<(start + 4)).allSatisfy({ abs(Int(pixels[$0]) - Int(previous[$0])) <= 18 }) {
                        fixed += 1
                    }
                }
            }
            previous = Array(pixels)
        }
        let comparisons = (images.count - 1) * count
        guard fixed * 2 >= comparisons else { return nil }
        return """
            At thumbnail size roughly \(100 * fixed / comparisons)% of the image stays similar between adjacent samples on average. \
            If these are different beats, check for a fixed backdrop with interchangeable inserts. A locked shot or \
            visual comparison can be exactly right when the change within it tells the story.
            """
    }
}

extension MCPServer {
    func recordPreview(_ scene: Scene, times: [Double]) {
        guard chat && scene.isDraft else { return }
        if draftReviews[scene.id]?.revision != scene.rev {
            draftReviews[scene.id] = DraftReview(revision: scene.rev)
        }
        draftReviews[scene.id]?.record(times)
    }

}
