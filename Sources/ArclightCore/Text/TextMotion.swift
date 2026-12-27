import CoreText
import Foundation

/// Interpolate real shaped glyphs between two editable text keys. Both endpoints
/// retain their own font fallback, kerning, wrapping and alignment.
struct TextChange: Hashable {
    let destination: String
    let letters: Bool
    let progress: Double
    let slide: Bool

    init?(_ n: EvalNode, evaluator: Evaluator, current: String) {
        guard let spec = n.props["textChange"]?.object,
            case .keys(let keys)? = n.node.props["text"],
            let i = keys.firstIndex(where: { $0.t > n.t }), i > 0
        else { return nil }
        let key = keys[i]
        let duration = min(spec["duration"]?.double ?? 0.45, key.t - keys[i - 1].t)
        guard key.ease != .hold, duration > 0, n.t > key.t - duration,
            let raw = evaluator.resolve(key.v).string
        else { return nil }
        var next = n
        next.props["text"] = .string(evaluator.variant?.text[raw] ?? raw)
        destination = TextLayoutInput.formatText(next)
        guard current != destination else { return nil }
        letters = spec["by"]?.string == "char"
        slide = spec["style"]?.string != "fade"
        progress = min(1, max(0, 1 - (key.t - n.t) / duration))
    }
}

/// A travelling emphasis on type that is already readable. Its duration covers
/// the whole line, so a later edit to the copy cannot push the end past the cut.
struct TextAccent: Hashable {
    let progress: Double
    let by: String
    let rise: Double
    let tint: RGBA?

    init?(_ n: EvalNode, evaluator: Evaluator) {
        guard let spec = n.props["textAccent"]?.object else { return nil }
        let start = spec["start"]?.double ?? 0, length = spec["duration"]?.double ?? 1
        guard length > 0, n.t > start, n.t < start + length else { return nil }
        progress = (n.t - start) / length
        by = spec["by"]?.string ?? "word"
        rise = spec["rise"]?.double ?? 0.1
        tint = spec["color"].flatMap { RGBA.parse(evaluator.resolve($0)) }
    }

    func weight(_ index: Int, count: Int) -> Double {
        let phase = count > 1 ? progress * 2.5 - 1.5 * Double(index) / Double(count - 1) : progress
        guard phase > 0, phase < 1 else { return 0 }
        let wave = sin(.pi * phase)
        return wave * wave
    }
}

extension TextLayout {
    private struct Mark: Hashable {
        let font: CTFont
        let glyph: CGGlyph
    }

    private struct Position: Hashable {
        let marks: [Mark]
        let x, baseline: CGFloat
    }

    /// First preserve whole words, even in letter mode. This prevents repeated
    /// letters being stolen from a shared word by a new prefix or an anagram.
    private func matches(_ other: TextLayout, letters: Bool) -> [Int: Int] {
        var paired: [Int: Int] = [:]
        var used = Set<Int>()
        func groups(_ layout: TextLayout, whole: Bool) -> [[Int]] {
            let glyphs = layout.glyphs
            guard whole else { return glyphs.indices.map { [$0] } }
            let words = Dictionary(grouping: glyphs.indices, by: { glyphs[$0].word })
            return words.keys.sorted().compactMap { words[$0] }
        }
        func signature(_ layout: TextLayout, _ group: [Int]) -> [Mark] {
            group.map { Mark(font: layout.glyphs[$0].font, glyph: layout.glyphs[$0].glyph) }
        }
        func position(_ layout: TextLayout, _ indices: [Int]) -> Position {
            let g = layout.glyphs[indices[0]]
            return Position(
                marks: signature(layout, indices), x: (g.x * 64).rounded(), baseline: (g.baseline * 64).rounded())
        }
        func bind(_ indices: [Int], _ match: [Int]) {
            for (a, b) in zip(indices, match) {
                paired[a] = b
                used.insert(b)
            }
        }
        for whole in letters ? [true, false] : [true] {
            let source = groups(self, whole: whole).filter { paired[$0[0]] == nil }
            let target = groups(other, whole: whole).filter { !used.contains($0[0]) }
            // Reserve exact holds before matching duplicate words in reading order.
            var fixed: [Position: [[Int]]] = [:]
            for indices in target.reversed() { fixed[position(other, indices), default: []].append(indices) }
            for indices in source {
                if let match = fixed[position(self, indices)]?.popLast() { bind(indices, match) }
            }
            var queues: [[Mark]: [[Int]]] = [:]
            for indices in target.reversed() where !used.contains(indices[0]) {
                queues[signature(other, indices), default: []].append(indices)
            }
            for indices in source where paired[indices[0]] == nil {
                let key = signature(self, indices)
                guard let match = queues[key]?.popLast() else { continue }
                bind(indices, match)
            }
        }
        return paired
    }

    /// Partition each reordered span into sequences that can travel side by side
    /// without crossing. A shared prefix, suffix or line in order stays on its rail.
    private func paths(_ matches: [Int: Int]) -> [Int: CGFloat] {
        let source = matches.keys.sorted()
        let destination = source.compactMap { matches[$0] }
        guard !zip(destination, destination.dropFirst()).allSatisfy({ $0 < $1 }) else { return [:] }
        let ranks = Dictionary(uniqueKeysWithValues: destination.sorted().enumerated().map { ($1, $0) })
        var result: [Int: CGFloat] = [:]
        var start = 0, furthest = 0
        for i in source.indices {
            furthest = max(furthest, ranks[destination[i]] ?? i)
            guard i == furthest else { continue }
            defer { start = i + 1 }
            guard start < i else { continue }
            var tails: [Int] = []
            var row: [Int] = []
            for j in start...i {
                // Descending tails. Pick the closest available predecessor.
                let target = destination[j]
                var low = 0, high = tails.count
                while low < high {
                    let mid = (low + high) / 2
                    if tails[mid] >= target { low = mid + 1 } else { high = mid }
                }
                if low == tails.count { tails.append(target) } else { tails[low] = target }
                row.append(low)
            }
            let center = CGFloat(tails.count - 1) * 0.5
            let step = min(1.16, 1.22 / max(0.5, center))
            for j in start...i { result[source[j]] = (CGFloat(row[j - start]) - center) * step }
        }
        return result
    }

    mutating func change(to next: TextLayout, using spec: TextChange) {
        let matched = matches(next, letters: spec.letters)
        let used = Set(matched.values)
        func smooth(_ x: Double) -> CGFloat {
            let t = max(0, min(1, x))
            return t * t * (3 - 2 * t)
        }
        let routes = lines.count == 1 && next.lines.count == 1 ? paths(matched) : [:]
        let travel = routes.isEmpty ? smooth(spec.progress) : smooth((spec.progress - 0.13) / 0.74)
        let lift = smooth(min(spec.progress, 1 - spec.progress) / 0.28) * capHeight
        let f = smooth(spec.progress)
        let distance = spec.slide ? capHeight * 1.22 : 0
        let outgoing = 1 - f
        let incoming = f
        var drawn: [Glyph] = []
        for (i, var g) in glyphs.enumerated() {
            if let j = matched[i] {
                let target = next.glyphs[j]
                g.x += (target.x - g.x) * travel
                g.baseline += (target.baseline - g.baseline) * travel + lift * (routes[i] ?? 0)
            } else {
                guard outgoing > 0.0001 else { continue }
                g.baseline -= (1 - outgoing) * distance
                g.opacity = outgoing
            }
            drawn.append(g)
        }
        if incoming > 0.0001 {
            for (i, var g) in next.glyphs.enumerated() where !used.contains(i) {
                g.baseline += (1 - incoming) * distance
                g.opacity = incoming
                drawn.append(g)
            }
        }
        glyphs = drawn
        if next.lines.count > lines.count { lines.append(contentsOf: next.lines.dropFirst(lines.count)) }
        width = max(width, next.width)
        height = max(height, next.height)
        minInkGap = min(minInkGap, next.minInkGap)
    }

    mutating func emphasize(_ accent: TextAccent) {
        let count = unitCount[accent.by] ?? 1
        for i in glyphs.indices {
            let w = accent.weight(unit(glyphs[i], accent.by), count: count)
            glyphs[i].baseline -= capHeight * accent.rise * w
            if let tint = accent.tint, w > 0 {
                glyphs[i].accent = (tint, w)
            }
        }
    }

    var visibleInk: CGRect? {
        var rect = CGRect.null
        for g in glyphs {
            if let ink = inkRect(g) { rect = rect.union(ink) }
        }
        return rect.isNull ? nil : rect
    }
}
