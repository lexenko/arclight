import Foundation
import simd

/// Fit plain copy by changing native size and wrap width only. Reopening the
/// layer or changing a language still uses the original string and typeface.
package struct CopyFit: Decodable {
    let text: String?
    let width: Double
    let height: Double?
    let minSize: Int
    let maxSize: Int?
    let maxLines: Int
    let balance: Bool?
    let shared: String?

    struct Candidate {
        let size: Int
        let width: Double
        let lines: Int
        let raggedness: Double
    }

    func measure(_ layer: Node, evaluator: Evaluator, at sharedSize: Int? = nil) throws -> Candidate {
        let id = layer.id
        guard layer.type == "text", layer.props["runs"] == nil, layer.props["baseline"] == nil,
            case .value(.string(let source)) = layer.props["text"],
            !["size", "font", "tracking", "lineHeight", "maxWidth", "uppercase", "tabular", "align", "valign"].contains(
                where: {
                    layer.props[$0]?.isAnimated == true
                })
        else { throw ModelError.invalid("\(id) needs plain, static typography to fit copy") }
        let copy = text ?? source
        guard !copy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, copy.utf16.count <= 2048,
            !copy.contains("{v}"), !source.contains("{v}"), evaluator.resolve(.string(copy)) == .string(copy),
            evaluator.resolve(.string(source)) == .string(source),
            evaluator.variant?.text[copy] == nil, evaluator.variant?.text[source] == nil
        else {
            throw ModelError.invalid(
                "\(id) needs 1…2048 characters without counters, theme references or active translations")
        }
        let original = layer.props["size"].map { evaluator.value($0, t: 0, T: 0).double ?? 0 } ?? 100
        let upper = maxSize ?? Int(exactly: original.rounded(.down)) ?? 0
        guard (1...2048).contains(upper), (1...upper).contains(minSize), (1...32).contains(maxLines),
            width > 0, width <= Double(SafeNumber.maxCanvas), height.map({ $0 > 0 && $0.isFinite }) ?? true,
            shared.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf8.count <= 128 }) ?? true
        else { throw ModelError.invalid("\(id) needs valid width, height, 1…32 lines and ordered sizes in 1…2048") }
        if let sharedSize, !(minSize...upper).contains(sharedSize) {
            throw ModelError.invalid("\(id) cannot share \(sharedSize)px within its \(minSize)…\(upper)px range")
        }

        var props = layer.props.mapValues { evaluator.value($0, t: 0, T: 0) }
        props["text"] = .string(copy)
        let node = EvalNode(node: layer, world: matrix_identity_float4x4, opacity: 1, t: 0, props: props)
        let input = TextLayoutInput(node, evaluator: evaluator)
        guard TextLayout.fontExists(input.font) else { throw ModelError.invalid("Missing font \(input.font)") }
        func layout(_ size: Int, _ measure: Double) -> TextLayout {
            TextLayout(
                text: input.text, fontName: input.font, size: CGFloat(size), tracking: input.tracking,
                lineHeight: input.lineHeight, align: input.align, tabular: input.tabular, maxWidth: measure,
                valign: input.valign)
        }
        let words = layout(upper, 0).unitCount["word"]
        func candidate(_ size: Int, _ measure: Double) -> Candidate? {
            let result = layout(size, measure)
            // Core Text will otherwise split even a single unbreakable label in a narrow slot.
            guard result.lines.count <= maxLines, result.unitCount["word"] == words,
                result.width <= measure + 0.001, !result.glyphs.isEmpty
            else { return nil }
            var box = CGRect.null
            var rows = Array(repeating: CGRect.null, count: result.lines.count)
            for g in result.glyphs {
                guard let r = result.inkRect(g) else { continue }
                box = box.union(r)
                rows[g.line] = rows[g.line].union(r)
            }
            guard !box.isNull, box.width <= width + 0.001, box.height <= (height ?? .infinity) + 0.001 else {
                return nil
            }
            let lengths = rows.map { $0.isNull ? 0 : Double($0.width) }
            let spread = (lengths.max() ?? 0) - (lengths.min() ?? 0)
            return Candidate(size: size, width: measure, lines: rows.count, raggedness: spread)
        }

        var best: Candidate?
        var low = sharedSize ?? minSize, high = sharedSize ?? upper
        while low <= high {
            let size = (low + high) / 2
            if let fit = candidate(size, width) {
                best = fit
                low = size + 1
            } else {
                high = size - 1
            }
        }
        guard var fit = best else {
            throw ModelError.invalid("\(id) cannot fit \(maxLines) lines at \(minSize)px or larger. Give it more room.")
        }
        // Tighten just the wrap measure when it balances a headline without
        // adding a line. Do not insert hard breaks or rewrite the wording.
        if fit.lines > 1 && balance != false {
            var left = 0.0, right = width
            for _ in 0..<12 where right - left > 1 {
                let measure = floor((left + right) / 2)
                if let next = candidate(fit.size, measure), next.lines == fit.lines {
                    if next.raggedness < fit.raggedness { fit = next }
                    right = measure
                } else {
                    left = measure
                }
            }
        }
        return fit
    }
}
