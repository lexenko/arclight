import AppKit
import ArclightCore
import SwiftUI

/// What the message list draws: a message, or the AI's work between messages (its thinking and tool calls) folded
/// into one line per turn.
enum ChatBlock: Identifiable {
    case item(ChatItem)
    case work([ChatItem])

    var id: String {
        switch self {
        case .item(let i): return i.id
        case .work(let w): return "work-" + (w.first?.id ?? "")
        }
    }

    static func group(_ items: [ChatItem]) -> [ChatBlock] {
        var out: [ChatBlock] = []
        var run: [ChatItem] = []
        func flush() {
            if !run.isEmpty { out.append(.work(run)) }
            run = []
        }
        for i in items {
            if i.kind == .tool || i.kind == .thinking { run.append(i) } else { flush(); out.append(.item(i)) }
        }
        flush()
        return out
    }
}

/// The AI's work between two messages: "Worked for 42s · 7 steps: read the scene, edited the scene". While it
/// runs: the step in progress, with the newest lines of its thinking. Click for every step.
struct ChatWorkGroup: View, Equatable {
    let steps: [ChatItem]
    let live: Bool
    var liveSpeed: Double? = nil
    @State private var userOpen: Bool?
    @State private var hover = false

    private var isOpen: Bool { userOpen ?? live }
    private var liveSpeedInt: Int? { live ? liveSpeed.map { Int($0.rounded()) } : nil }

    static func == (a: Self, b: Self) -> Bool {
        a.live == b.live && a.liveSpeedInt == b.liveSpeedInt && a.steps == b.steps
    }

    var body: some View {
        let failed = steps.filter { $0.kind == .tool && $0.ok == false }.count
        let current = live ? steps.last : nil
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withMotion(Motion.snappy) { userOpen = !isOpen }
            } label: {
                HStack(spacing: 7) {
                    Group {
                        if live {
                            ProgressView().controlSize(.mini)
                        } else if failed > 0 {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(UI.warning)
                        } else {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(UI.success.opacity(0.85))
                        }
                    }
                    .font(.system(size: 11)).frame(width: 14)
                    Text(title(current, failed: failed)).font(UI.small).foregroundStyle(live || hover ? UI.label2 : UI.dim)
                        .lineLimit(1).truncationMode(.tail).shimmering(live)
                    Spacer(minLength: 4)
                    if live, let s = liveSpeed {
                        Text(ChatTurnFooter.speed(s))
                            .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(UI.faint)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hover ? UI.hover : UI.raised.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(UI.border, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
            .help(isOpen ? "Hide the steps" : "Show each step")
            if isOpen {
                HStack(alignment: .top, spacing: 8) {
                    Rectangle().fill(UI.border.opacity(0.85)).frame(width: 1).padding(.leading, 16)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(steps) { s in
                            if s.kind == .thinking {
                                ChatThinkingRow(item: s, live: live && s.id == steps.last?.id && s.duration == nil)
                            } else {
                                ChatToolRow(item: s)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 2)
                .transition(.opacity)
            }
        }
        .onChange(of: live) { was, now in
            if was && !now {
                withMotion(Motion.snappy) { userOpen = nil }
            }
        }
    }

    private func title(_ current: ChatItem?, failed: Int) -> String {
        let tools = steps.filter { $0.kind == .tool }
        if let c = current {
            if c.kind == .thinking { return "Thinking…" }
            return ChatToolNames.doing(c.tool ?? "") + "…" + (tools.count > 1 ? "  ·  step \(tools.count)" : "")
        }
        var s = Self.span(steps).map { "Worked for " + Self.duration($0) } ?? (tools.isEmpty ? "Thought" : "Worked")
        if !tools.isEmpty {
            var seen: [String] = []
            for t in tools {
                let d = ChatToolNames.done(t.tool ?? "")
                if !seen.contains(d) { seen.append(d) }
            }
            s += " · \(tools.count) step\(tools.count == 1 ? "" : "s"): "
                + seen.prefix(3).map { $0.prefix(1).lowercased() + $0.dropFirst() }.joined(separator: ", ")
            if seen.count > 3 { s += "…" }
        }
        if failed > 0 { s += " · \(failed) failed" }
        return s
    }

    /// From the first step's start to the last one's end, where the steps know their times.
    static func span(_ steps: [ChatItem]) -> TimeInterval? {
        let starts = steps.compactMap(\.started)
        guard let first = starts.min() else { return nil }
        let end = steps.compactMap { s in s.started.map { $0.addingTimeInterval(s.duration ?? 0) } }.max() ?? first
        let d = end.timeIntervalSince(first)
        return d >= 1 ? d : nil
    }

    static func duration(_ d: TimeInterval) -> String {
        let s = Int(d.rounded())
        return s < 60 ? "\(s)s" : s % 60 == 0 ? "\(s / 60)m" : "\(s / 60)m \(s % 60)s"
    }
}

/// The AI's reply: Markdown blocks, model badge on the author line, and hover-animated turn stats + copy button.
struct ChatAssistantRow: View {
    let text: String
    let live: Bool
    /// When the reply began, for its "✦ Arclight · <model> · 14:32" line (shown on a turn's first reply only).
    var author: Date? = nil
    var showsAuthor = false
    /// The model id or label for the turn, shown as a subtle badge next to "Arclight".
    var model: String? = nil
    /// The turn this reply ends, for the hover-revealed stats under it.
    var turn: ChatTurn?
    @State private var hover = false
    @State private var copyConfirming = false

    var body: some View {
        let statsShown = hover && !live
        let copyShown = (hover || copyConfirming) && !live
        VStack(alignment: .leading, spacing: 4) {
            if showsAuthor {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 11, weight: .medium)).foregroundStyle(UI.ai)
                    Text("Arclight").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(UI.label2)
                    if let m = (model ?? turn?.model), !m.isEmpty {
                        Text(ChatLine.shortModel(m))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(UI.dim)
                            .lineLimit(1)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(UI.raised))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.border, lineWidth: 0.5))
                    }
                    if let d = author {
                        Text(d.formatted(date: .omitted, time: .shortened)).font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(UI.faint)
                    }
                }
                .padding(.bottom, 2)
            }
            ChatMarkdown(text: text, live: live)
            // Keep height stable while the reply streams; stats reveal smoothly on hover once finished.
            HStack(spacing: 6) {
                if let turn {
                    TurnOutcomeBadge(outcome: turn.outcome)
                    ChatTurnFooter(turn: turn, includeOutcome: false)
                        .opacity(statsShown ? 1 : 0)
                        .offset(y: statsShown ? 0 : 2)
                        .animation(Motion.animation(UI.fade), value: statsShown)
                }
                Spacer(minLength: 0)
                CopyIconButton(help: "Copy message", onCopiedChange: { copyConfirming = $0 }) {
                    ChatRow.copy(text)
                }
                .opacity(copyShown ? 1 : 0)
                .offset(y: copyShown ? 0 : 2)
                .animation(Motion.animation(UI.fade), value: copyShown)
                .allowsHitTesting(copyShown)
                .disabled(live)
            }
            .frame(height: 22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { Button("Copy Message") { ChatRow.copy(text) } }
    }
}

/// Markdown the model writes, block by block: paragraphs, headings, bullet and numbered lists, code fences.
/// Inline styles (bold, italic, code, links) inside each block.
struct ChatMarkdown: View {
    let text: String
    /// Still being written: its new blocks fade in.
    var live = false

    private static let parsed: NSCache<NSString, Boxed<[Block]>> = {
        let c = NSCache<NSString, Boxed<[Block]>>()
        c.countLimit = 600
        return c
    }()

    /// `blocks`, remembered (a long chat is scrolled through many times). A reply being written only grows at its
    /// end: what comes before its last blank line outside a code fence is final, so only the rest is parsed again.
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

    /// The last blank line of `s` that isn't inside a code fence.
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

    /// Combines contiguous paragraphs, headings, and lists into one `AttributedString` so users can drag-select
    /// across multiple paragraphs cleanly without per-paragraph selection walls.
    private static func proseAttributedString(_ blocks: [Block], live: Bool) -> AttributedString {
        if !live {
            let key = blocks.map(\.cacheKey).joined(separator: "\u{1E}") as NSString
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

/// Fades a view in when it first appears (a new block of a reply being written), without animating the layout
/// around it.
private struct FadeIn: ViewModifier {
    let enabled: Bool
    @State private var shown = false

    func body(content: Content) -> some View {
        content.opacity(!enabled || shown ? 1 : 0)
            .onAppear { if enabled { withMotion(.easeOut(duration: 0.35)) { shown = true } } }
    }
}

/// Composer image/3D model selector: matching Arclight `HeaderChip` opening a custom stationary `popoverChrome`
/// with a `SegmentedChoice` (Images | 3D) and hoverable `OptionRow`s (Alibaba Token Plan + fal.ai).
struct ChatModelMenu: View {
    @State private var models = ImageSettings.models
    @State private var hasKey = true
    @State private var popover = PopoverToggle()
    @State private var tab = "Images"

    private var hasCustomSelection: Bool {
        models.generate != ModelCatalog.auto || models.model3D != ModelCatalog.auto
    }

    var body: some View {
        HeaderChip(active: popover.isPresented, action: { popover.toggle() }) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.stack").font(.system(size: 10, weight: .medium))
                        .foregroundStyle(UI.dim)
                    Text(short(models.generate)).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(popover.isPresented ? 180 : 0))
                }
                .fixedSize()
                HStack(spacing: 3) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "photo.stack").font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(hasCustomSelection ? UI.accent : UI.dim)
                        if hasCustomSelection {
                            Circle().fill(UI.accent).frame(width: 4.5, height: 4.5).offset(x: 3, y: -2)
                        }
                    }
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(popover.isPresented ? 180 : 0))
                }
                .fixedSize()
            }
        }
        .help("Image model: \(name(models.generate)) · 3D model: \(name(models.model3D))")
        .fastPopover(isPresented: $popover.presented, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SegmentedChoice(value: tab, options: ["Images", "3D"]) { tab = $0 }
                        .frame(width: 140)
                    Spacer()
                    if !hasKey {
                        Button("Add key…") { popover.dismiss(); ChatSettingsLink.open() }
                            .buttonStyle(HoverButtonStyle(name: "add image key", height: 22))
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if tab == "Images" {
                            SmallCapsLabel("Alibaba Token Plan").padding(.horizontal, 6).padding(.top, 2)
                            ForEach(ModelCatalog.alibabaImages) { e in
                                OptionRow(title: e.label, detail: "\(e.priceNote) · \(e.bestFor)", on: models.generate == e.id) {
                                    models.generate = e.id; ImageSettings.models = models; popover.dismiss()
                                }
                            }
                            SmallCapsLabel("fal.ai").padding(.horizontal, 6).padding(.top, 6)
                            OptionRow(
                                title: "Auto", detail: "Best fal.ai model for each picture",
                                on: models.generate == ModelCatalog.auto
                            ) {
                                models.generate = ModelCatalog.auto; ImageSettings.models = models; popover.dismiss()
                            }
                            ForEach(ModelCatalog.images) { e in
                                OptionRow(title: e.label, detail: detail(e), on: models.generate == e.id) {
                                    models.generate = e.id; ImageSettings.models = models; popover.dismiss()
                                }
                            }
                        } else {
                            OptionRow(
                                title: "Auto", detail: "Trellis 2 ($0.30), Trellis ($0.02) for drafts",
                                on: models.model3D == ModelCatalog.auto
                            ) {
                                models.model3D = ModelCatalog.auto; ImageSettings.models = models; popover.dismiss()
                            }
                            ForEach(ModelCatalog.models3D) { e in
                                OptionRow(title: e.label, detail: detail(e), on: models.model3D == e.id) {
                                    models.model3D = e.id; ImageSettings.models = models; popover.dismiss()
                                }
                            }
                        }
                    }
                }
                .frame(height: 240)
            }
            .popoverChrome(width: 330)
            .onAppear { hasKey = KeychainStore.hasAnyImageKey }
        }
        .onAppear {
            models = ImageSettings.models
        }
    }

    private func detail(_ e: ModelCatalog.Entry) -> String {
        "\(e.priceNote) · \(e.bestFor)" + (e.expensive ? " (expensive)" : "")
    }

    private func name(_ id: String) -> String {
        id == ModelCatalog.auto ? "Auto" : ModelCatalog.entry(id)?.label ?? id
    }

    private func short(_ id: String) -> String { name(id) }
}

/// One line of the message list: a block and what is drawn with it.
struct ChatLine: Identifiable {
    let block: ChatBlock
    /// The first reply of a turn: shows who wrote it and when.
    var author = false
    /// The model answering this block (set on assistant replies from their owning turn).
    var model: String?
    /// The first line of a new day ("Today", "Yesterday", "Mon 18 Nov"), drawn above it.
    var day: String?
    /// The last line of a finished turn: the turn's time, length, tokens and cost, drawn below it.
    var turn: ChatTurn?
    var id: String { block.id }
    /// The line is an assistant reply (which draws its turn's line itself).
    var isReply: Bool { if case .item(let i) = block { i.kind == .assistant } else { false } }

    static func lines(_ items: [ChatItem], turns: [ChatTurn], running: Bool, now: Date = Date()) -> [ChatLine] {
        let byItem = Dictionary(turns.compactMap { t in t.item.map { ($0, t) } }, uniquingKeysWith: { _, b in b })
        var out: [ChatLine] = []
        var lastDay: DateComponents?
        var open: ChatTurn?
        func close() {
            if let t = open, !t.running, !out.isEmpty { out[out.count - 1].turn = t }
            open = nil
        }
        for block in ChatBlock.group(items) {
            var line = ChatLine(block: block)
            if case .item(let i) = block {
                if i.kind == .user || (i.kind == .choice && byItem[i.id] != nil) {
                    close()
                    open = byItem[i.id]
                }
                if i.kind == .user, let d = i.created {
                    let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
                    if c != lastDay {
                        line.day = Self.day(d, now: now)
                        lastDay = c
                    }
                }
                if i.kind == .assistant {
                    line.model = open?.model
                    if case .item(let p)? = out.last?.block, p.kind == .assistant {} else { line.author = true }
                }
            }
            out.append(line)
        }
        if !running { close() }
        return out
    }

    /// Clean display label for a turn's model id (Anthropic or Hermes).
    static func shortModel(_ raw: String) -> String {
        ChatPricing.model(raw)?.label ?? HermesModelOption.shortId(raw)
    }

    static func day(_ d: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "Today" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// "Today", centred between two hairlines.
struct ChatDayDivider: View {
    let title: String
    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(UI.border).frame(height: 1)
            Text(title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(UI.faint).fixedSize()
            Rectangle().fill(UI.border).frame(height: 1)
        }
        .padding(.vertical, 4)
    }
}

/// Outcome indicator kept visible even when detailed turn stats are hidden until hover.
struct TurnOutcomeBadge: View {
    let outcome: ChatTurn.Outcome?
    var body: some View {
        switch outcome {
        case .stopped?:
            Text("Stopped").font(.system(size: 10.5, weight: .medium)).foregroundStyle(UI.warning)
        case .failed?:
            Text("Failed").font(.system(size: 10.5, weight: .medium)).foregroundStyle(UI.danger)
        default:
            EmptyView()
        }
    }
}

/// Hover-only turn footer for non-assistant lines (such as standalone tool-only turns).
struct HoverTurnFooter: View {
    let turn: ChatTurn
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            TurnOutcomeBadge(outcome: turn.outcome)
            ChatTurnFooter(turn: turn, includeOutcome: false)
                .opacity(hover ? 1 : 0)
                .offset(y: hover ? 0 : 2)
                .animation(Motion.animation(UI.fade), value: hover)
            Spacer(minLength: 0)
        }
        .frame(height: 18)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// Under a finished turn: when it ended, how long it took, the tokens it used and what it cost.
struct ChatTurnFooter: View {
    let turn: ChatTurn
    var includeOutcome = true

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("·").foregroundStyle(UI.faint.opacity(0.6)) }
                Text(p)
            }
            if includeOutcome, turn.outcome == .stopped { Text("· stopped").foregroundStyle(UI.warning) }
            if includeOutcome, turn.outcome == .failed { Text("· failed").foregroundStyle(UI.danger) }
        }
        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(UI.faint)
        .help(details)
    }

    private var parts: [String] {
        var p: [String] = []
        if let d = turn.duration { p.append(ChatWorkGroup.duration(max(1, d))) }
        if !turn.tokens.isEmpty { p.append(Self.tokens(turn.tokens.total) + " tokens") }
        if let s = turn.tokensPerSecond { p.append(Self.speed(s)) }
        if let c = turn.cost { p.append(Self.money(c)) }
        return p
    }

    private var details: String {
        let t = turn.tokens
        var lines: [String] = []
        if let m = turn.model { lines.append("Model: \(m)") }
        if !t.isEmpty {
            lines.append(
                "Tokens: \(Self.tokens(t.input)) in, \(Self.tokens(t.output)) out, "
                    + "\(Self.tokens(t.cacheRead)) from the cache, \(Self.tokens(t.cacheWrite)) cached")
        }
        if let s = turn.tokensPerSecond {
            lines.append("Speed: \(Self.speed(s)) (\(Self.tokens(t.output)) out)")
        }
        if turn.requests > 0 { lines.append("Model requests: \(turn.requests)") }
        if turn.tools > 0 { lines.append("Tool calls: \(turn.tools)") }
        if let c = turn.context { lines.append("Context: \(Self.tokens(c))" + (turn.contextWindow.map { " of \(Self.tokens($0))" } ?? "")) }
        if let c = turn.cost { lines.append("Cost: \(Self.money(c))" + (turn.backend == .api ? " (estimated from list prices)" : "")) }
        return lines.joined(separator: "\n")
    }

    static func speed(_ tokPerSec: Double) -> String {
        tokPerSec >= 10 ? "\(Int(tokPerSec.rounded())) tok/s" : String(format: "%.1f tok/s", tokPerSec)
    }

    static func tokens(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6)
            : n >= 10_000 ? "\(n / 1000)k" : n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)"
    }

    static func money(_ v: Double) -> String { v < 0.01 ? "<$0.01" : String(format: "$%.2f", v) }
}
