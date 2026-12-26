import CoreGraphics
import Foundation
import ImageIO

public enum StillFormat: String, CaseIterable, Sendable {
    case png, jpg
    public var ext: String { rawValue }
}

extension ImageFile {
    public static func jpegData(_ img: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil)
        else { return nil }
        let opts: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImageDestinationBackgroundColor: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
        ]
        CGImageDestinationAddImage(dest, img, opts as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    public static func jpegFitting(_ img: CGImage, maxBytes: Int) -> (data: Data, quality: Double)? {
        var last: (Data, Double)?
        for q in stride(from: 0.92, through: 0.399, by: -0.06) {
            guard let d = jpegData(img, quality: q) else { return nil }
            last = (d, q)
            if d.count <= maxBytes { return (d, q) }
        }
        return last.map { ($0.0, $0.1) }
    }
}

public struct StillExporter {
    public static let youtubeMaxBytes = 2 * 1024 * 1024

    public struct Options: Sendable {
        public var format: StillFormat = .png
        public var scale: Double = 1
        public var transparent = false
        public var quality: Double?
        public var maxBytes: Int?
        public init() {}

        public static var youtube: Options {
            var o = Options(); o.format = .jpg; o.maxBytes = StillExporter.youtubeMaxBytes; return o
        }
    }

    public struct Result: Sendable {
        public let url: URL
        public let width: Int
        public let height: Int
        public let bytes: Int
        public let quality: Double?
        public var overLimit: Bool
    }

    let renderer: Renderer
    private let collisionPolicy: ExportCollisionPolicy
    public init(renderer: Renderer, collisionPolicy: ExportCollisionPolicy = .fail) {
        self.renderer = renderer
        self.collisionPolicy = collisionPolicy
    }

    public func export(
        artboard: Artboard, thumbnail: Thumbnail, project: Project, assets: URL?, to url: URL, options o: Options
    ) throws -> Result {
        try renderer.withExportSettings {
            let destination = try ExportDestination(url, policy: collisionPolicy)
            defer { destination.cleanup() }
            let scene = artboard.asScene(thumbnail: thumbnail.id, rev: thumbnail.rev)
            let renderedProject = project.rendering(thumbnail)
            try MediaInventory.checkVisualInputs(
                scene, project: renderedProject, assets: assets, expr: renderer.evaluator.expr)
            let img = try renderer.image(
                scene: scene, project: renderedProject, assets: assets, time: 0, scale: o.scale,
                transparent: o.transparent && o.format == .png)
            switch o.format {
            case .png:
                try ImageFile.writePNG(img, to: destination.staged)
                let n = (try? FileManager.default.attributesOfItem(atPath: destination.staged.path)[.size] as? Int) ?? 0
                return Result(
                    url: try destination.publish(), width: img.width, height: img.height, bytes: n, quality: nil,
                    overLimit: o.maxBytes.map { n > $0 } ?? false)
            case .jpg:
                let enc: (data: Data, quality: Double)?
                if let q = o.quality {
                    enc = ImageFile.jpegData(img, quality: q).map { ($0, q) }
                } else if let m = o.maxBytes {
                    enc = ImageFile.jpegFitting(img, maxBytes: m)
                } else {
                    enc = ImageFile.jpegData(img, quality: 0.92).map { ($0, 0.92) }
                }
                guard let enc else { throw RenderError.readback }
                try enc.data.write(to: destination.staged, options: .atomic)
                return Result(
                    url: try destination.publish(), width: img.width, height: img.height, bytes: enc.data.count,
                    quality: enc.quality,
                    overLimit: o.maxBytes.map { enc.data.count > $0 } ?? false)
            }
        }
    }

    public static func youtubeScale(for a: Artboard) -> Double {
        let long = Double(max(a.width, a.height, 1)), short = Double(max(min(a.width, a.height), 1))
        return min(Double(Artboard.youtubeSize[0]) / long, Double(Artboard.youtubeSize[1]) / short)
    }

    public static func pixelSize(of a: Artboard, scale: Double) -> (width: Int, height: Int) {
        Renderer.pixelSize(width: a.width, height: a.height, scale: scale)
    }
}
