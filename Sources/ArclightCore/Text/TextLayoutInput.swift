import Foundation

/// The critic and renderer must resolve exactly the same typography. This value is also
/// the layout cache key, so every new input participates in equality automatically.
struct TextLayoutInput: Hashable {
    var text: String
    var change: TextChange?
    var accent: TextAccent?
    let font: String
    let size: CGFloat
    let tracking: CGFloat
    let lineHeight: CGFloat
    let align: String
    let tabular: Bool
    let maxWidth: CGFloat
    let valign: String
    let runs: [TextLayout.Run]?

    init(_ node: EvalNode, evaluator: Evaluator) {
        text = Self.formatText(node)
        font = node.str("font", evaluator.resolve("$display").string ?? "Helvetica-Bold")
        size = node.num("size", 100)
        tracking = node.num("tracking", 0)
        lineHeight = node.num("lineHeight", 1.1)
        align = node.str("align", "left")
        tabular = node.bool("tabular", false)
        maxWidth = node.num("maxWidth", 0)
        valign = node.str("valign", "top")
        let parsed = TextLayout.parseRuns(node.props["runs"])
        if node.bool("uppercase", false) {
            runs = parsed?.map { run in
                var copy = run
                copy.text = run.text.uppercased()
                return copy
            }
        } else {
            runs = parsed
        }
        if runs?.isEmpty != false {
            change = TextChange(node, evaluator: evaluator, current: text)
        }
        accent = TextAccent(node, evaluator: evaluator)
    }

    func layout() -> TextLayout {
        applyingMotion { $0.shaped() }
    }

    func applyingMotion(shape: (TextLayoutInput) -> TextLayout) -> TextLayout {
        var input = self
        input.change = nil
        input.accent = nil
        var result = shape(input)
        if let change {
            input.text = change.destination
            result.change(to: shape(input), using: change)
        }
        if let accent { result.emphasize(accent) }
        return result
    }

    func shaped() -> TextLayout {
        TextLayout(
            text: text, fontName: font, size: size, tracking: tracking, lineHeight: lineHeight, align: align,
            tabular: tabular, maxWidth: maxWidth, valign: valign, runs: runs)
    }

    static func formatText(_ n: EvalNode) -> String {
        var text = n.str("text", "")
        if text.contains("{v}") {
            let v = n.num("value", 0), dec = Int(min(6, max(0, n.num("decimals", 0))))
            var s = String(format: "%.\(dec)f", v)
            if let sep = n.props["thousands"]?.string, !sep.isEmpty {
                let parts = s.split(separator: ".", maxSplits: 1).map(String.init)
                var intPart = parts[0], neg = false
                if intPart.hasPrefix("-") { neg = true; intPart.removeFirst() }
                var grouped = ""
                for (i, c) in intPart.reversed().enumerated() {
                    if i > 0 && i % 3 == 0 { grouped.append(contentsOf: sep.reversed()) }; grouped.append(c)
                }
                s = (neg ? "-" : "") + String(grouped.reversed()) + (parts.count > 1 ? "." + parts[1] : "")
            }
            text = text.replacingOccurrences(of: "{v}", with: s)
        }
        return n.bool("uppercase", false) ? text.uppercased() : text
    }
}
