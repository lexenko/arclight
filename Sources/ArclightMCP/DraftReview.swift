import ArclightCore
import CoreGraphics
import Foundation

/// A crop helps with detail, but does not establish what the whole frame looks like.
/// Track successful full-frame samples independently of any detail inspections.
struct DraftReview {
    let revision: Int
    private var sheets: [(times: [Double], comparison: UUID?)] = []
    private(set) var inspected = false

    init(revision: Int) { self.revision = revision }

    mutating func record(_ times: [Double], comparison: UUID? = nil) {
        inspected = true
        guard !times.isEmpty else { return }
        sheets.append((times, comparison))
        if sheets.count > 32 { sheets.removeFirst() }
    }

    private func sameTime(_ sample: Double, _ proposed: Double) -> Bool {
        abs(sample - proposed) < 0.000001
    }

    func comparisons(at time: Double) -> Set<UUID> {
        Set(
            sheets.compactMap { sheet in
                guard let t = sheet.times.first, sameTime(t, time) else { return nil }
                return sheet.comparison
            })
    }

    func covers(_ times: [Double], together: Bool) -> Bool {
        if !together {
            return times.allSatisfy { time in sheets.contains { $0.times.contains { sameTime($0, time) } } }
        }
        // The reviewer must see the proposed cuts in order. Extra samples are fine.
        return sheets.contains { sheet in
            var pending = times[...]
            for sample in sheet.times {
                if let next = pending.first, sameTime(sample, next) { pending = pending.dropFirst() }
            }
            return pending.isEmpty
        }
    }
}

enum DraftImages {
    /// A second, uncaptioned view of the same pixels. Reduce before tiling so that
    /// a narrow portrait and a widescreen draft remain equally easy to inspect.
    static func valueStudy(_ frames: [CGImage]) throws -> Data {
        let thumbnails = try frames.map { image -> CGImage in
            let scale = min(1, 180 / Double(max(image.width, image.height)))
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { throw RenderError.readback }
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let result = context.makeImage() else { throw RenderError.readback }
            return result
        }
        let sheet = try ContactSheet.tile(thumbnails, labels: [])
        guard let jpeg = ContactSheet.jpeg(sheet) else { throw RenderError.readback }
        return jpeg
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
    func invalidatePreview(_ scene: Scene) {
        guard chat else { return }
        draftReviews[scene.id] = scene.isDraft ? DraftReview(revision: scene.rev) : nil
    }

    /// A revision made outside this chat also invalidates the prior inspection.
    func currentReview(_ scene: Scene) -> DraftReview? {
        guard let prior = draftReviews[scene.id] else { return nil }
        return prior.revision == scene.rev ? prior : DraftReview(revision: scene.rev)
    }

    func recordPreview(_ scene: Scene, times: [Double], comparison: UUID? = nil) {
        guard chat && scene.isDraft else { return }
        if draftReviews[scene.id]?.revision != scene.rev {
            invalidatePreview(scene)
        }
        draftReviews[scene.id]?.record(times, comparison: comparison)
    }
}
