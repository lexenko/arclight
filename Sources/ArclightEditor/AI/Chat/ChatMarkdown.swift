import AppKit
import ArclightCore
import SwiftUI

struct ChatMarkdown: View {
    let text: String
    var live = false

    private static let parsed: NSCache<NSString, Boxed<[Block]>> = {
        let c = NSCache<NSString, Boxed<[Block]>>()
        c.countLimit = 600
        return c
    }()

    static func cachedBlocks(_ text: String, live: Bool) -> [Block] {
        if live, let cut = settledEnd(text) {
            return cachedBlocks(String(text[..<cut.lowerBound]), live: false) + blocks(String(text[cut.upperBound...]))
        }
        if live { return blocks(text) }
        if let hit = parsed.object(forKey: text as NSString) { return hit.value }
        let b = blocks(text)
        parsed.setObject(Boxed(b), forKey: text as NSString)
        return b
    }

    private static func settledEnd(_ s: String) -> Range<String.Index>? {
        var end = s.endIndex
        while let gap = s.range(of: "\n\n", options: .backwards, range: s.startIndex..<end) {
            let fences = s[..<gap.lowerBound].split(separator: "\n", omittingEmptySubsequences: false)
                .filter { $0.drop { $0 == " " || $0 == "\t" }.hasPrefix("```") }.count
            if fences % 2 == 0 { return gap }
            end = gap.lowerBound
        }
        return nil
    }

    enum Block: Equatable {
        case paragraph(String)
        case heading(String, Int)
        case bullet(String, Int)
        case numbered(String, String)
        case code(String)

        fileprivate var cacheKey: String {
            switch self {
            case .paragraph(let s): return "p:\(s)"
            case .heading(let s, let l): return "h\(l):\(s)"
            case .bullet(let s, let i): return "b\(i):\(s)"
            case .numbered(let s, let n): return "n\(n):\(s)"
            case .code(let s): return "c:\(s)"
            }
        }
    }

    enum Segment: Equatable {
        case prose([Block])
        case code(String)
    }

    static func segments(_ blocks: [Block]) -> [Segment] {
        var out: [Segment] = []
        var run: [Block] = []
        func flush() {
            if !run.isEmpty { out.append(.prose(run)); run = [] }
        }
        for b in blocks {
            if case .code(let s) = b {
                flush()
                out.append(.code(s))
            } else {
                run.append(b)
            }
        }
        flush()
        return out
    }

    private static let proseCache: NSCache<NSString, Boxed<AttributedString>> = {
        let c = NSCache<NSString, Boxed<AttributedString>>()
        c.countLimit = 800
        return c
    }()

    static func blocks(_ s: String) -> [Block] {
        var out: [Block] = []
        var para: [String] = []
        var code: [String]?
        func flush() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))) }
            para = []
        }
        for raw in s.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if let h = line.firstIndex(where: { $0 != "#" }), line.hasPrefix("#"), line[h] == " " {
                flush()
                out.append(
                    .heading(
                        String(line[h...]).trimmingCharacters(in: .whitespaces),
                        line.distance(from: line.startIndex, to: h)))
                continue
            }
            let indent = raw.prefix { $0 == " " }.count / 2
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush(); out.append(.bullet(String(line.dropFirst(2)), indent)); continue
            }
            if let dot = line.firstIndex(where: { $0 == "." || $0 == ")" }), dot > line.startIndex,
                line[..<dot].allSatisfy(\.isNumber), line.index(after: dot) < line.endIndex,
                line[line.index(after: dot)] == " "
            {
                flush()
                out.append(.numbered(String(line[line.index(dot, offsetBy: 2)...]), String(line[..<dot])))
                continue
            }
            para.append(raw)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }

    var body: some View {
        let blocks = Self.cachedBlocks(text, live: live)
        let segs = Self.segments(blocks)
        return VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(segs.enumerated()), id: \.offset) { i, seg in
                switch seg {
                case .prose(let run):
                    let attr = Self.proseAttributedString(run, live: live && i == segs.count - 1)
                    Text(attr)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .code(let s):
                    codeBlock(s)
                        .modifier(FadeIn(enabled: live))
                }
            }
        }
    }

    private static func proseAttributedString(_ blocks: [Block], live: Bool) -> AttributedString {
        if !live {
            let key = ([AppTheme.current.rawValue] + blocks.map(\.cacheKey)).joined(separator: "\u{1E}") as NSString
            if let hit = proseCache.object(forKey: key) { return hit.value }
            let built = buildProse(blocks, liveLast: false)
            proseCache.setObject(Boxed(built), forKey: key)
            return built
        }
        return buildProse(blocks, liveLast: true)
    }

    private static func buildProse(_ blocks: [Block], liveLast: Bool) -> AttributedString {
        var out = AttributedString()
        for (i, b) in blocks.enumerated() {
            let isLast = liveLast && i == blocks.count - 1
            if i > 0 {
                let sep = (isListItem(blocks[i - 1]) && isListItem(b)) ? "\n" : "\n\n"
                var gap = AttributedString(sep)
                gap.font = .system(size: 13)
                out.append(gap)
            }
            switch b {
            case .paragraph(let s):
                out.append(styledMarkdown(s, size: 13, weight: .regular, color: UI.text, live: isLast))
            case .heading(let s, let level):
                let sz: CGFloat = level <= 1 ? 15 : level == 2 ? 14 : 13
                out.append(styledMarkdown(s, size: sz, weight: .semibold, color: UI.text, live: isLast))
            case .bullet(let s, let indent):
                var prefix = AttributedString(String(repeating: "  ", count: indent) + "• ")
                prefix.font = .system(size: 13)
                prefix.foregroundColor = UI.dim
                out.append(prefix)
                out.append(styledMarkdown(s, size: 13, weight: .regular, color: UI.text, live: isLast))
            case .numbered(let s, let n):
                var prefix = AttributedString("\(n). ")
                prefix.font = .system(size: 13).monospacedDigit()
                prefix.foregroundColor = UI.dim
                out.append(prefix)
                out.append(styledMarkdown(s, size: 13, weight: .regular, color: UI.text, live: isLast))
            case .code:
                break
            }
        }
        return out
    }

    private static func isListItem(_ b: Block) -> Bool {
        switch b {
        case .bullet, .numbered: return true
        default: return false
        }
    }

    private static func styledMarkdown(
        _ s: String, size: CGFloat, weight: Font.Weight, color: Color, live: Bool
    ) -> AttributedString {
        var a = live ? ChatRow.liveMarkdown(s) : ChatRow.markdown(s)
        for run in a.runs {
            let r = run.range
            let intent = run.inlinePresentationIntent ?? []
            let isLink = run.link != nil
            if intent.contains(.code) {
                a[r].font = .system(size: max(11, size - 1), design: .monospaced)
                a[r].foregroundColor = UI.label2
                a[r].backgroundColor = UI.raised
            } else {
                let effectiveWeight: Font.Weight = intent.contains(.stronglyEmphasized) ? .semibold : weight
                var f = Font.system(size: size, weight: effectiveWeight)
                if intent.contains(.emphasized) { f = f.italic() }
                a[r].font = f
                if a[r].foregroundColor == nil {
                    a[r].foregroundColor = isLink ? UI.accent : color
                }
            }
        }
        return a
    }

    private func codeBlock(_ s: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(s).font(UI.monoSmall).foregroundStyle(UI.label2).textSelection(.enabled).padding(9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.border, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            CopyIconButton(help: "Copy code") { ChatRow.copy(s) }
                .padding(4)
        }
    }
}

private struct FadeIn: ViewModifier {
    let enabled: Bool
    @State private var shown = false

    func body(content: Content) -> some View {
        content.opacity(!enabled || shown ? 1 : 0)
            .onAppear { if enabled { withMotion(.easeOut(duration: 0.35)) { shown = true } } }
    }
}
