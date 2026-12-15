import ArclightCore
import SwiftUI

struct ChatLine: Identifiable {
    let id: String
    let block: ChatBlock
    var author = false
    var model: String?
    var day: String?
    var turn: ChatTurn?
    var isReply: Bool { if case .item(let i) = block { i.kind == .assistant } else { false } }

    static func lines(_ items: [ChatItem], turns: [ChatTurn], running: Bool, now: Date = Date()) -> [ChatLine] {
        let byItem = Dictionary(turns.compactMap { t in t.item.map { ($0, t) } }, uniquingKeysWith: { _, b in b })
        var out: [ChatLine] = []
        var used: Set<String> = []
        var lastDay: DateComponents?
        var start = 0
        var open: ChatTurn?
        func close() {
            if var t = open, !t.running, start < out.count {
                // Older interrupted sessions recorded text but no completion token count.
                if t.backend?.acp != nil, t.tokens.output == 0, t.estimatedSpeed == nil,
                    let seconds = t.duration, seconds >= 1
                {
                    var chars = 0
                    for row in out[start...] {
                        switch row.block {
                        case .item(let i) where i.kind == .assistant: chars += i.text.utf8.count
                        case .work(let steps): for i in steps where i.kind == .thinking { chars += i.text.utf8.count }
                        default: break
                        }
                    }
                    if chars > 0 { t.estimatedSpeed = Double(chars) / 4 / seconds }
                }
                for index in start..<out.count {
                    switch out[index].block {
                    case .work: out[index].turn = t
                    case .item(let item) where item.kind == .assistant || item.kind == .choice: out[index].turn = t
                    default: break
                    }
                }
                if !out[start...].contains(where: { $0.turn != nil }) { out[out.count - 1].turn = t }
            }
            start = out.count
            open = nil
        }
        for block in ChatBlock.group(items) {
            let base = block.id
            var lineID = base
            var suffix = 2
            while !used.insert(lineID).inserted {
                lineID = "\(base)#\(suffix)"
                suffix += 1
            }
            var line = ChatLine(id: lineID, block: block)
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

    static func shortModel(_ raw: String) -> String {
        ChatPricing.model(raw)?.label ?? CodexModelCatalog.shortName(raw) ?? HermesModelOption.shortId(raw)
    }

    static func day(_ d: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "Today" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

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
        if !turn.tokens.isEmpty { p.append(Self.tokens(turn.tokens.total) + " processed") }
        if let s = turn.tokensPerSecond { p.append((turn.tokens.output == 0 ? "≈" : "") + Self.speed(s)) }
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
            lines.append(
                turn.tokens.output == 0
                    ? "Estimated speed: \(Self.speed(s))" : "Speed: \(Self.speed(s)) (\(Self.tokens(t.output)) out)")
        }
        if turn.requests > 0 { lines.append("Model requests: \(turn.requests)") }
        if turn.tools > 0 { lines.append("Tool calls: \(turn.tools)") }
        if let c = turn.context {
            lines.append("Context: \(Self.tokens(c))" + (turn.contextWindow.map { " of \(Self.tokens($0))" } ?? ""))
        }
        if let c = turn.cost {
            lines.append(
                "Cost: \(Self.money(c))"
                    + (turn.backend == .api || turn.backend == .gateway ? " (estimated from list prices)" : ""))
        }
        return lines.joined(separator: "\n")
    }

    static func speed(_ tokPerSec: Double) -> String {
        tokPerSec >= 10 ? "\(Int(tokPerSec.rounded())) tok/s" : String(format: "%.1f tok/s", tokPerSec)
    }

    static func tokens(_ n: Int) -> String {
        n >= 1_000_000
            ? String(format: "%.1fM", Double(n) / 1e6)
            : n >= 10_000 ? "\(n / 1000)k" : n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)"
    }

    static func money(_ v: Double) -> String { v < 0.01 ? "<$0.01" : String(format: "$%.2f", v) }
}
