import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public protocol ImageProvider: Sendable {
    var name: String { get }
    func generate(prompt: String, width: Int, height: Int, seed: Int?) async throws -> CGImage
    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws
        -> GeneratedImage
    func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions, references: [CGImage]
    ) async throws -> GeneratedImage
    func fill(image: CGImage, mask: CGImage, prompt: String, seed: Int?) async throws -> CGImage
    func removeBackground(image: CGImage) async throws -> CGImage
    func upscale(image: CGImage, factor: Int) async throws -> CGImage
    func depth(image: CGImage) async throws -> CGImage
    func model3D(image: CGImage) async throws -> Data
}

public struct GenerateOptions: Sendable, Equatable {
    public var transparent = false
    public var quality: String?
    public var purpose: ModelCatalog.Purpose?
    public var extra: [String: JSONValue] = [:]
    public var fallback = true
    /// Explicit user consent to upload reference images to the remote provider.
    public var uploadReferences = false
    public init(
        transparent: Bool = false, quality: String? = nil, purpose: ModelCatalog.Purpose? = nil,
        extra: [String: JSONValue] = [:], fallback: Bool = true, uploadReferences: Bool = false
    ) {
        self.transparent = transparent; self.quality = quality; self.purpose = purpose; self.extra = extra
        self.fallback = fallback; self.uploadReferences = uploadReferences
    }
}

public struct GeneratedImage: @unchecked Sendable {
    public var image: CGImage
    public var model: String
    public var failed: [String] = []
    public var warnings: [String] = []
}

extension ImageProvider {
    public func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions
    ) async throws -> GeneratedImage {
        GeneratedImage(image: try await generate(prompt: prompt, width: width, height: height, seed: seed), model: name)
    }

    public func generate(
        prompt: String, width: Int, height: Int, seed: Int?, options: GenerateOptions, references: [CGImage]
    ) async throws -> GeneratedImage {
        var g = try await generate(prompt: prompt, width: width, height: height, seed: seed, options: options)
        if !references.isEmpty {
            g.warnings.append(
                "\(name) can't condition on reference images; generated from the prompt only — references were not uploaded"
            )
        }
        return g
    }

    public func model3D(image: CGImage) async throws -> Data {
        throw ImageAIError.unsupported("\(name) can't make 3D models")
    }

    public func depth(image: CGImage) async throws -> CGImage {
        throw ImageAIError.unsupported("\(name) can't make depth maps")
    }
}

public enum ImageAIError: Error, CustomStringConvertible, Equatable {
    case noKey
    case unsupported(String)
    case http(Int, String)
    case failed(String)
    case badImage

    public var description: String {
        switch self {
        case .noKey:
            return
                "image generation is off: add a fal.ai API key in Settings ▸ AI (or set FAL_KEY for agents and the CLI). Background removal works without one."
        case .unsupported(let s): return s
        case .http(let code, let body): return "fal.ai returned HTTP \(code): \(body.prefix(300))"
        case .failed(let s): return s
        case .badImage: return "not a readable image"
        }
    }
}

public enum ImageData {
    public static func png(_ img: CGImage) -> Data? { encode(img, type: UTType.png.identifier) }

    public static func encode(_ img: CGImage, type: String, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type as CFString, 1, nil) else {
            return nil
        }
        let opts: [CFString: Any] = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] } ?? [:]
        CGImageDestinationAddImage(dest, img, opts as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    public static func decode(_ data: Data) throws -> CGImage {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
            let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw ImageAIError.badImage }
        return img
    }

    public static func load(_ url: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw ImageAIError.badImage }
        return img
    }

    public static func dataURI(_ img: CGImage) throws -> String {
        guard let d = png(img) else { throw ImageAIError.badImage }
        return "data:image/png;base64," + d.base64EncodedString()
    }

    public static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(
            data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    public static func mask(width w: Int, height h: Int, white r: CGRect) -> CGImage? {
        guard let ctx = context(w, h) else { return nil }
        ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height))
        return ctx.makeImage()
    }

    public static func crop(_ img: CGImage, _ r: CGRect) -> CGImage? {
        img.cropping(to: r.integral.intersection(CGRect(x: 0, y: 0, width: img.width, height: img.height)))
    }

    public static func resize(_ img: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = context(w, h) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    public static func padded(_ img: CGImage, left: Int, top: Int, right: Int, bottom: Int) -> (CGImage, CGImage)? {
        let w = img.width + left + right, h = img.height + top + bottom
        guard let ctx = context(w, h) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(img, in: CGRect(x: left, y: bottom, width: img.width, height: img.height))
        guard let canvas = ctx.makeImage(), let m = context(w, h) else { return nil }
        m.setFillColor(CGColor(gray: 1, alpha: 1)); m.fill(CGRect(x: 0, y: 0, width: w, height: h))
        m.setFillColor(CGColor(gray: 0, alpha: 1))
        let k = 4
        m.fill(CGRect(x: left + k, y: bottom + k, width: max(0, img.width - 2 * k), height: max(0, img.height - 2 * k)))
        guard let mask = m.makeImage() else { return nil }
        return (canvas, mask)
    }
}

enum ImageHTTP {
    static let maxDownloadBytes = 50 * 1024 * 1024

    static func download(_ urlString: String, session: URLSession, provider: String) async throws -> Data {
        if urlString.hasPrefix("data:"), let comma = urlString.firstIndex(of: ",") {
            let payload = String(urlString[urlString.index(after: comma)...])
            guard payload.utf8.count <= maxDownloadBytes * 2, let d = Data(base64Encoded: payload),
                d.count <= maxDownloadBytes
            else {
                throw ImageAIError.failed("\(provider): bad result data")
            }
            return d
        }
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https",
            let host = url.host, !host.isEmpty
        else {
            throw ImageAIError.failed("\(provider): bad result URL")
        }
        let (data, resp) = try await session.data(from: url)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else {
            throw ImageAIError.failed("\(provider): couldn't download the result (HTTP \(code))")
        }
        guard data.count <= maxDownloadBytes else {
            throw ImageAIError.failed("\(provider): result too large")
        }
        return data
    }
}
