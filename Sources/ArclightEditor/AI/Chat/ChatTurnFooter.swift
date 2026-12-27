import ArclightCore
import SwiftUI

struct ChatReply: Equatable, Identifiable {
    let id: String
    let parts: [String]

    // Keep the original Markdown and only join the parts when copying.
    var text: String { parts.joined(separator: "\n\n") }
}

struct ChatLine: Identifiable {
    let id: String
    let block: ChatBlock
    var author = false
    var model: String?
    var day: String?
    var turn: ChatTurn?
    var reply: ChatReply?
    var endsTurn = false
    var isReply: Bool { if case .item(let i) = block { i.kind == .assistant } else { false } }

    static func lines(_ items: [ChatItem], turns: [ChatTurn], running: Bool, now: Date = Date()) -> [ChatLine] {
        let byItem = Dictionary(turns.compactMap { t in t.item.map { ($0, t) } }, uniquingKeysWith: { _, b in b })
        var out: [ChatLine] = []
        var used: Set<String> = []
        var lastDay: DateComponents?
        var start = 0
        var open: ChatTurn?
        var needsAuthor = true
        var parts: [String] = []
        func close() {
            // Imported and older conversations can have replies without usage records.
            let turn = open?.running == false ? open : nil
            if start < out.count, turn != nil || !parts.isEmpty {
                let reply = parts.isEmpty ? nil : ChatReply(id: out[start].id, parts: parts)
                var last = out.count - 1
                for index in start..<out.count {
                    switch out[index].block {
                    case .work: break
                    case .item(let item) where item.kind == .assistant || item.kind == .choice: break
                    default: continue
                    }
                    out[index].turn = turn
                    out[index].reply = reply
                    last = index
                }
                out[last].turn = turn
                out[last].endsTurn = true
            }
            start = out.count
            open = nil
            parts = []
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
                    needsAuthor = true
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
                    // Tool calls and notices can split one reply into several messages.
                    line.author = needsAuthor
                    needsAuthor = false
                    if i.text.contains(where: { !$0.isWhitespace }) { parts.append(i.text) }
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

/// Only the footer observes hover changes. Keep the same action when crossing tool rows.
@Observable final class ChatReplyHover {
    private(set) var replyID: String?
    @ObservationIgnored private var lineID: String?

    func update(_ inside: Bool, on line: ChatLine) {
        guard let reply = line.reply else { return }
        if inside {
            lineID = line.id
            replyID = reply.id
        } else if lineID == line.id {
            lineID = nil
            replyID = nil
        }
    }
}

struct ChatTurnFooter: View {
    let turn: ChatTurn?
    let reply: ChatReply?
    let hover: ChatReplyHover
    let copy: (String) -> Void
    @State private var confirming = false

    var body: some View {
        HStack(spacing: 6) {
            if let turn { statistics(turn) }
            if let reply {
                let visible = hover.replyID == reply.id || confirming
                Spacer(minLength: 0)
                CopyIconButton(help: "Copy reply", showLabelWhenCopied: false, onCopiedChange: { confirming = $0 }) {
                    copy(reply.text)
                }
                .accessibilityLabel("Copy reply")
                .fixedSize()
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .animation(Motion.animation(UI.fade), value: visible)
            }
        }
    }

    private func statistics(_ turn: ChatTurn) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(parts(turn).enumerated()), id: \.offset) { i, p in
                if i > 0 { Text("·").foregroundStyle(UI.faint.opacity(0.6)) }
                Text(p)
            }
            if turn.outcome == .stopped { Text("· stopped").foregroundStyle(UI.warning) }
            if turn.outcome == .failed { Text("· failed").foregroundStyle(UI.danger) }
        }
        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(UI.faint)
        .help(details(turn))
    }

    private func parts(_ turn: ChatTurn) -> [String] {
        var p: [String] = []
        if let d = turn.duration { p.append(ChatWorkGroup.duration(max(1, d))) }
        if !turn.tokens.isEmpty { p.append(Self.tokens(turn.tokens.total) + " processed") }
        if let s = turn.tokensPerSecond { p.append((turn.measuredSpeed == nil ? "≈" : "") + Self.speed(s)) }
        if let c = turn.cost { p.append(Self.money(c)) }
        return p
    }

    private func details(_ turn: ChatTurn) -> String {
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
                turn.measuredSpeed == nil
                    ? "Estimated streaming average ≈\(Self.speed(s))"
                    : "Model-time average \(Self.speed(s)) (\(Self.tokens(t.output)) out)")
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
