import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal
import simd

final class SpriteAtlas {
    struct Cell { var uv: SIMD4<Float>; var aspect: Float; var height: Float; var rimOffset: Float = 0 }
    let texture: MTLTexture
    let cells: [Cell]

    init(texture: MTLTexture, cells: [Cell]) { self.texture = texture; self.cells = cells }

    func cell(for inst: Instance) -> Cell { cells[min(inst.variant, cells.count - 1)] }

    static let defaultGlyphFont = "AppleSymbols"

    /// Keep the item boundaries, nested fields and types in the key. A glyph or
    /// a path can contain any delimiter used by a flat string representation.
    struct CacheKey: Hashable {
        let height: Int
        let symbols: String
        let imageDates: [String]
        let content: Data

        init?(items: [[String: JSONValue]], height: Int, assets: URL?) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let data = try? encoder.encode(items) else { return nil }
            self.height = height
            content = data
            symbols = SymbolRasterCache.stamp(project: assets?.deletingLastPathComponent())
            imageDates = items.compactMap { $0["src"]?.string }.map {
                SymbolRasterCache.fileDate(AssetPath.url($0, assets: assets))
            }
        }
    }

    static func rasterHeight(for projectedPixels: Float) -> Int {
        let padded = projectedPixels * 1.2
        if padded >= 1024 { return 1024 }
        guard padded > 64 else { return 64 }
        return 1 << Int(ceil(log2(padded)))
    }

    private enum Kind { case glyph(CTLine, CGRect), image(CGImage), shape(String), vector(VectorSprite) }

    private struct Entry {
        let kind: Kind
        let width: Int
        let height: Float
        let widthScale: Float

        var hasRim: Bool {
            if case .vector(let vector) = kind { return vector.rim != nil }
            return false
        }

        init?(_ item: [String: JSONValue], rasterHeight R: Int, assets: URL?) {
            let worldHeight = Float(item["height"]?.double ?? 100)
            widthScale = Float(item["widthScale"]?.double ?? 1)
            guard worldHeight > 0, worldHeight.isFinite, widthScale.isFinite else { return nil }
            let resolved = Self.source(item, rasterHeight: R, worldHeight: worldHeight, assets: assets)
            guard resolved.width.isFinite, resolved.width < Double(SafeNumber.maxCanvas) + 1 else { return nil }
            kind = resolved.kind
            width = Int(max(1, resolved.width))
            if case .vector(let vector) = resolved.kind {
                self.height = worldHeight * Float(vector.bounds.height)
            } else {
                self.height = worldHeight
            }
        }

        private static func source(
            _ item: [String: JSONValue], rasterHeight R: Int, worldHeight: Float, assets: URL?
        ) -> (kind: Kind, width: Double) {
            var vec: VectorSprite?
            if let sym = item["symbol"]?.string {
                vec = Symbols.sprite(sym, project: assets?.deletingLastPathComponent())
            } else if let name = item["piece"]?.string {
                vec = Symbols.sprite("chess/\(name)", project: nil)
            } else if item["path"] != nil {
                vec = try? SVGPath.sprite(item)
            }
            if var v = vec {
                if item["rim"]?.bool == false { v.rim = nil }
                if let rw = item["rimWidth"]?.double { v.rimWidth = CGFloat(rw) }
                let margin = v.rim == nil ? 0 : v.rimWidth
                let bh = v.bounds.height
                return (.vector(v), Double(ceil((v.bounds.width + margin) / bh * CGFloat(R))))
            }
            if let glyph = item["glyph"]?.string {
                let name = item["font"]?.string ?? defaultGlyphFont
                return Self.glyph(glyph, font: name, rasterHeight: R)
            }
            if let src = item["src"]?.string {
                let url = AssetPath.url(src, assets: assets)
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                else { return (.shape("rect"), Double(R)) }
                let width = Double(R) * Double(image.width) / Double(max(image.height, 1))
                return (.image(image), width)
            }
            let width = item["width"]?.double ?? Double(worldHeight)
            return (.shape(item["shape"]?.string ?? "ellipse"), Double(R) * width / Double(worldHeight))
        }

        private static func glyph(
            _ g: String, font fontName: String, rasterHeight R: Int
        ) -> (kind: Kind, width: Double) {
            let probe = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: g,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
                            fontName as CFString, 100, nil)
                    ]))
            let pb = CTLineGetBoundsWithOptions(probe, .useGlyphPathBounds)
            guard pb.height > 0 else { return (.shape("rect"), Double(R)) }
            let size = 100 * CGFloat(R) / pb.height
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: g,
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
                            fontName as CFString, size, nil),
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
                            red: 1, green: 1, blue: 1, alpha: 1),
                    ]))
            let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            return (.glyph(line, b), Double(ceil(b.width)))
        }

        func draw(in ctx: CGContext, x: Int, y y0: Int, size R: Int, rimY rimY0: Int) {
            let rect = CGRect(x: x, y: y0, width: width, height: R)
            switch kind {
            case .glyph(let line, let b):
                ctx.textPosition = CGPoint(x: CGFloat(x) - b.minX, y: CGFloat(y0) - b.minY)
                CTLineDraw(line, ctx)
            case .image(let img): ctx.draw(img, in: rect)
            case .shape(let s): if s == "rect" { ctx.fill(rect) } else { ctx.fillEllipse(in: rect) }
            case .vector(let v):
                let b = v.bounds
                let margin = v.rim == nil ? 0 : v.rimWidth / 2
                let k = CGFloat(R) / b.height
                func place(_ baseY: Int) {
                    ctx.translateBy(x: CGFloat(x) + (margin - b.minX) * k, y: CGFloat(baseY) - b.minY * k)
                    ctx.scaleBy(x: k, y: k)
                }
                ctx.saveGState(); place(y0)
                for f in v.fills { ctx.addPath(f); ctx.fillPath(using: v.evenOdd ? .evenOdd : .winding) }
                ctx.restoreGState()
                if let rim = v.rim {
                    ctx.saveGState(); place(rimY0)
                    ctx.setLineWidth(v.rimWidth); ctx.setLineCap(.round); ctx.setLineJoin(.round)
                    ctx.addPath(rim); ctx.strokePath()
                    ctx.restoreGState()
                }
            }
        }
    }

    static func build(
        items: [[String: JSONValue]], rasterHeight R: Int, device: MTLDevice, queue: MTLCommandQueue, assets: URL?
    ) -> SpriteAtlas? {
        let pad = 10
        guard !items.isEmpty, (1...SafeNumber.maxCanvas).contains(R) else { return nil }
        var entries: [Entry] = []
        var W = pad
        for item in items {
            guard let entry = Entry(item, rasterHeight: R, assets: assets) else { return nil }
            W += entry.width + pad
            guard W <= SafeNumber.maxCanvas else { return nil }
            entries.append(entry)
        }

        let rowH = R + pad * 2
        let H = rowH * (entries.contains(where: \.hasRim) ? 2 : 1)
        guard H <= SafeNumber.maxCanvas,
            let ctx = CGContext(
                data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.setFillColor(white)
        ctx.setStrokeColor(white)
        let y0 = H - rowH + pad, rimY0 = pad
        var x = pad, cells: [Cell] = []
        for entry in entries {
            entry.draw(in: ctx, x: x, y: y0, size: R, rimY: rimY0)
            let w = entry.width, top = H - y0 - R
            cells.append(
                Cell(
                    uv: SIMD4(
                        Float(x) / Float(W), Float(top) / Float(H), Float(x + w) / Float(W), Float(top + R) / Float(H)),
                    aspect: Float(w) / Float(R) * entry.widthScale, height: entry.height,
                    rimOffset: entry.hasRim ? Float(rowH) / Float(H) : 0))
            x += w + pad
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: W, height: H, mipmapped: true)
        desc.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: desc), let data = ctx.data else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: data, bytesPerRow: W * 4)
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex); blit.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        }
        return SpriteAtlas(texture: tex, cells: cells)
    }
}
