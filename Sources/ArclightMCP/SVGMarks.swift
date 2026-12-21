import ArclightCore
import Foundation

/// Inline SVG shorthand for families of marks. Expand once, before the normal PNG import.
/// Only numbers are substituted. No host runtime, scene expressions or per-frame work.
enum SVGMarks {
    static let guide = """
        # Drawing repeated marks
        In asset_write's inline svg, put <repeat count="90">…</repeat> around SVG marks. Within it, \
        {formula} inserts a number. i = 0…n-1, n = count, t = i/(n-1) from 0 to 1. Use decimal numbers, \
        + - * /, parentheses, pi, sin(x) and cos(x) in radians, sqrt(x), abs(x), floor(x), rand(x) deterministic \
        0…1. Reuse the same argument for correlated marks. Vary length, spacing and direction with form and light.
        <repeat count="56"><path d="M{10+3*i} 80 q{8*t} {-40+12*rand(i)} 2 -50 l2 50Z"/></repeat>
        <repeat count="90"><circle cx="{300*rand(i)}" cy="{120*rand(i+99)}" r="{0.3+1.2*t}"/></repeat>
        Place groups, transforms and clipping outside repeats. Multiple repeats are fine. No nesting. \
        Up to 4096 copies and 2 MB expanded per SVG. Use separate assets for independently moving parts.
        """

    static func expand(_ svg: String) throws -> String {
        guard svg.contains("<repeat") else { return svg }
        var rest = svg[...], output = ""
        // Bound the evaluated input separately from the output. A long formula may emit one digit.
        var copies = 4096, work = 4_000_000
        func append(_ fragment: String) throws {
            guard fragment.utf8.count <= AssetSource.maxInlineBytes - output.utf8.count else {
                throw ToolError("Expanded SVG exceeds 2 MB. Reduce the repeat count or split the layers.")
            }
            output += fragment
        }
        while let start = rest.range(of: "<repeat") {
            try append(String(rest[..<start.lowerBound]))
            rest = rest[start.upperBound...]
            guard let end = rest.firstIndex(of: ">"),
                let tag = rest[..<end].wholeMatch(of: #/\s+count\s*=\s*(["'])([0-9]+)(["'])\s*/#),
                tag.1 == tag.3, let count = Int(tag.2), count > 0, count <= copies
            else { throw ToolError("Use <repeat count=\"50\">…</repeat> with 1–4096 copies total.") }
            copies -= count
            rest = rest[rest.index(after: end)...]
            guard let close = rest.range(of: "</repeat>"), !rest[..<close.lowerBound].contains("<repeat") else {
                throw ToolError("Close each </repeat> before starting another.")
            }
            let fragment = rest[..<close.lowerBound]
            rest = rest[close.upperBound...]
            work -= fragment.utf8.count * count
            guard work >= 0 else { throw ToolError("Too many repeated marks. Split this SVG or reduce counts.") }
            let parts = try template(fragment, count: count)
            for i in 0..<count {
                for part in parts { try append(part(Double(i))) }
            }
        }
        try append(String(rest))
        return output
    }

    private static func template(_ body: Substring, count: Int) throws -> [(Double) throws -> String] {
        var parts: [(Double) throws -> String] = []
        var rest = body
        while let open = rest.firstIndex(of: "{") {
            guard parts.count < 1024 else { throw ToolError("Split repeats with more than 1024 formulas.") }
            let literal = String(rest[..<open])
            rest = rest[rest.index(after: open)...]
            guard let close = rest.firstIndex(of: "}"), rest[..<close].utf8.count <= 128 else {
                throw ToolError("Use {formula} with at most 128 characters inside a repeat.")
            }
            let expression = rest[..<close]
            var parser = Formula(text: expression, count: Double(count))
            let value: Formula.Value
            do { value = try parser.parse() } catch { throw ToolError("In {\(expression)}: \(error)") }
            parts.append { i in
                let x = value(i)
                guard x.isFinite, abs(x) <= 1_000_000 else {
                    throw ToolError(
                        "Invalid {\(expression)} at i=\(Int(i)). Check division, roots and coordinate range.")
                }
                let rounded = (x * 1000).rounded() / 1000
                return literal + (Int(exactly: rounded).map(String.init) ?? String(rounded))
            }
            rest = rest[rest.index(after: close)...]
        }
        let tail = String(rest)
        parts.append { _ in tail }
        return parts
    }

    /// Parse once per placeholder. Length is bounded before recursive descent.
    private struct Formula {
        typealias Value = (Double) -> Double
        var text: Substring
        let count: Double

        mutating func take(_ c: Character) -> Bool {
            while text.first?.isWhitespace == true { text.removeFirst() }
            guard text.first == c else { return false }
            text.removeFirst()
            return true
        }

        mutating func parse() throws -> Value {
            let value = try sum()
            guard text.isEmpty else { throw ToolError("Unexpected repeat syntax near '\(text)'") }
            return value
        }

        mutating func sum() throws -> Value {
            var value = try product()
            while true {
                let left = value
                if take("+") {
                    let right = try product()
                    value = { left($0) + right($0) }
                } else if take("-") {
                    let right = try product()
                    value = { left($0) - right($0) }
                } else {
                    return value
                }
            }
        }

        mutating func product() throws -> Value {
            var value = try atom()
            while true {
                let left = value
                if take("*") {
                    let right = try atom()
                    value = { left($0) * right($0) }
                } else if take("/") {
                    let right = try atom()
                    value = { left($0) / right($0) }
                } else {
                    return value
                }
            }
        }

        mutating func atom() throws -> Value {
            if take("-") {
                let value = try atom()
                return { -value($0) }
            }
            let number = text.prefix { $0.isNumber || $0 == "." }
            if let value = Double(number) {
                text = text[number.endIndex...]
                return { _ in value }
            }
            let word = text.prefix { $0.isLetter }
            text = text[word.endIndex...]
            let n = count
            switch word {
            case "i": return { $0 }
            case "n": return { _ in n }
            case "t": return { $0 / max(1, n - 1) }
            case "pi": return { _ in .pi }
            default: break
            }
            guard take("(") else { throw ToolError("Expected a number, i, n, t or a function. See guide(\"marks\").") }
            let arg = try sum()
            guard take(")") else { throw ToolError("Missing closing parenthesis in repeat formula.") }
            switch word {
            case "": return arg
            case "sin": return { sin(arg($0)) }
            case "cos": return { cos(arg($0)) }
            case "abs": return { abs(arg($0)) }
            case "sqrt": return { sqrt(arg($0)) }
            case "floor": return { floor(arg($0)) }
            case "rand":
                return {
                    let x = sin(arg($0) * 12.9898 + 78.233) * 43758.5453
                    return x - floor(x)
                }
            default: throw ToolError("Unknown repeat function '\(word)'. See guide(\"marks\").")
            }
        }
    }
}
