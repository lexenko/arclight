import CoreText
import Foundation
import simd

/// Keep caches local to one preflight. Animated counters and tracking can
/// produce a different Core Text layout at every frame.
struct LayoutGeometry {
    struct Ink {
        var rows: [CGRect]
        var lineCount: Int
        var size: Double
        var limit: String?
    }

    let assets: URL?
    private var images = [String: CGSize?]()
    private var cache = [TextLayoutInput: Ink]()
    private var shaped = 0

    init(assets: URL?) { self.assets = assets }

    mutating func ink(_ node: EvalNode, evaluator: Evaluator) throws -> Ink {
        let input = TextLayoutInput(node, evaluator: evaluator)
        var ink: Ink
        if let prior = cache[input] {
            ink = prior
        } else {
            let length =
                (input.runs?.reduce(0) { $0 + $1.text.utf16.count } ?? input.text.utf16.count)
                + (input.change?.destination.utf16.count ?? 0)
            shaped += length
            guard length <= 8192, shaped <= 1_000_000 else {
                throw ModelError.invalid("Too much changing type to measure in one layout scan")
            }
            let layout = input.layout()
            var rows = [CGRect](repeating: .null, count: layout.lines.count)
            var minimum = CGFloat.infinity
            for glyph in layout.glyphs {
                guard let rect = layout.inkRect(glyph) else { continue }
                rows[glyph.line] = rows[glyph.line].union(rect)
                minimum = min(minimum, CTFontGetSize(glyph.font))
            }
            ink = Ink(rows: rows.filter { !$0.isNull }, lineCount: rows.count, size: Double(minimum))
            if cache.count >= 256 { cache.removeAll(keepingCapacity: true) }
            cache[input] = ink
        }
        ink.size *= Double(simd_length(node.world.columns.1))
        ink.rows = ink.rows.map { M.transformRect($0, matrix: node.world) }
        if node.props["reveal"] != nil {
            ink.limit = "shows final line boxes only. Inspect the per-glyph reveal in motion."
        }
        return ink
    }

    mutating func bounds(_ node: EvalNode, evaluator: Evaluator) -> CGRect? {
        if node.node.type == "image" {
            guard let assets, let image = SceneCritic.imageGeometry(node, assets: assets, cache: &images)
            else { return nil }
            let size = image.visible
            return M.transformRect(
                CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height),
                matrix: node.world)
        }
        if node.node.type == "shape", node.str("shape", "rect") == "line" {
            // Use the drawn segment, not a box around the full, untrimmed path.
            let to = node.props["to"]?.doubles ?? [100, 0]
            let trim = node.props["trim"]?.doubles ?? [0, 1]
            guard to.count == 2, trim.count == 2 else { return nil }
            let length = hypot(to[0], to[1])
            guard length > 0, trim[1] > trim[0] else { return .null }
            let width = node.num("strokeWidth", 4)
            let pad = node.str("cap", "butt") == "round" ? width / 2 : 0
            let segment = CGRect(
                x: length * trim[0] - pad, y: -width / 2,
                width: length * (trim[1] - trim[0]) + 2 * pad, height: width)
            return M.transformRect(segment, matrix: node.world * M.rotateZ(Float(atan2(to[1], to[0]))))
        }
        return SceneCritic.screenBounds(node, evaluator: evaluator)
    }
}

extension TextLayout {
    func inkRect(_ g: Glyph) -> CGRect? {
        var id = g.glyph
        let box = CTFontGetBoundingRectsForGlyphs(g.font, .default, &id, nil, 1)
        guard box.width > 0, box.height > 0 else { return nil }
        return CGRect(x: g.x + box.minX, y: g.baseline - box.maxY, width: box.width, height: box.height)
    }
}
