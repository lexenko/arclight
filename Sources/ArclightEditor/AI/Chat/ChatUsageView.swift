import ArclightCore
import SwiftUI

struct ChatUsageButton: View {
    let chat: ChatController
    let chats: ChatStore
    var compact: Bool = false
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        let limits = chats.limits
        let headline = limits?.headline
        let context = chat.transcript.context
        if limits != nil || context != nil || !chat.transcript.totalTokens.isEmpty {
            let measured = headline.flatMap(Self.used) ?? context?.fraction
            let fraction = measured ?? 0
            let pct = Int((fraction * 100).rounded())
            Button {
                popover.toggle()
            } label: {
                HStack(spacing: 5) {
                    if measured != nil {
                        UsageRing(fraction: fraction, tint: Self.tint(fraction, headline?.status ?? limits?.status))
                            .frame(width: 13, height: 13)
                    } else {
                        Image(systemName: "chart.bar").font(UI.small)
                    }
                    if !compact && measured != nil {
                        Text("\(pct)%").font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    }
                }
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: compact ? 24 : nil, height: 22)
                .padding(.horizontal, compact ? 0 : 6)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover || popover ? UI.hover : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }.fixedSize()
            .help(
                headline.map { "\($0.label): \(Int(((Self.used($0) ?? 0) * 100).rounded()))% used" }
                    ?? (measured == nil ? "Token usage · context unavailable" : "Context used (\(pct)%)")
            )
            .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
                ChatUsagePopover(chat: chat, limits: limits).frame(width: 290)
            }
        }
    }

    static func used(_ w: ChatLimits.Window) -> Double? {
        if let u = w.used { return u }
        guard let l = w.limit, let r = w.remaining, l > 0 else { return nil }
        return 1 - Double(r) / Double(l)
    }

    static func tint(_ fraction: Double, _ status: ChatLimits.Status?) -> Color {
        if status == .rejected || fraction >= 0.95 { return UI.danger }
        if status == .warning || fraction >= 0.8 { return UI.warning }
        return UI.accent
    }
}

struct UsageRing: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(UI.border, lineWidth: 2.2)
            Circle().trim(from: 0, to: max(0.02, min(1, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

private struct ChatUsagePopover: View {
    @AppStorage("chat.codexEarlyCompaction") private var early = false
    let chat: ChatController
    let limits: ChatLimits?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let l = limits, !l.windows.isEmpty {
                section(l.source == .api || l.source == .gateway ? "Rate limits" : "Plan limits") {
                    ForEach(l.windows) { w in bar(w.label, ChatUsageButton.used(w), detail: resets(w), status: w.status)
                    }
                    if l.usingOverage == true {
                        Label("Using extra usage", systemImage: "creditcard").font(UI.small).foregroundStyle(UI.warning)
                    }
                }
            }
            if let c = chat.transcript.context {
                section("Context") {
                    bar(
                        "\(ChatTurnFooter.tokens(c.used))"
                            + (c.window.map { " of \(ChatTurnFooter.tokens($0))" } ?? ""),
                        c.fraction, detail: c.model, status: nil)
                }
            } else if !chat.transcript.totalTokens.isEmpty {
                Text("The provider hasn’t reported the current context size.").font(UI.small).foregroundStyle(UI.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let turn = chat.transcript.turns.last, turn.backend == .codex {
                section("Last Codex turn") {
                    if turn.requests > 0 { row("Model requests", "\(turn.requests)") }
                    if turn.tools > 0 || turn.codexCustomCalls != nil {
                        row("Reported calls", "\(max(turn.tools, turn.codexCustomCalls ?? 0))")
                    }
                    if let n = turn.reasoningTokens { row("Reasoning tokens", "\(n)") }
                    if let compacted = turn.codexCompacted {
                        row("Compaction", compacted ? "Confirmed" : "None reported")
                    }
                    ThemedCheckbox("Ask Codex to compact at 80%", isOn: $early).font(UI.small)
                    Text(
                        early
                            ? "For Arclight chats, starting next turn with a measured window. Codex may summarize older details."
                            : "Codex controls when to summarize. Context shows the last reported size."
                    )
                    .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            let t = chat.transcript.totalTokens
            if !t.isEmpty {
                section("Cumulative usage") {
                    row("Total processed", ChatTurnFooter.tokens(t.total))
                    row("Read · written", "\(ChatTurnFooter.tokens(t.prompt)) · \(ChatTurnFooter.tokens(t.output))")
                    if t.cacheRead > 0 { row("Cached input", ChatTurnFooter.tokens(t.cacheRead)) }
                    Text("Repeated input counts on each model request. This total can exceed the context window.")
                        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                    if let c = chat.transcript.totalCost { row("Cost", ChatTurnFooter.money(c)) }
                    row("Turns", "\(chat.transcript.turns.count)")
                }
            }
            if limits == nil {
                Text("Limits show up after the next reply, when the provider reports them.")
                    .font(UI.small).foregroundStyle(UI.faint).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(UI.panel)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 9.5, weight: .semibold)).tracking(0.6).foregroundStyle(UI.faint)
            content()
        }
    }

    private func bar(_ title: String, _ used: Double?, detail: String?, status: ChatLimits.Status?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(UI.small).foregroundStyle(UI.text)
                Spacer()
                if let u = used { Text("\(Int((u * 100).rounded()))%").font(UI.monoSmall).foregroundStyle(UI.label2) }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(UI.raised)
                    Capsule().fill(ChatUsageButton.tint(used ?? 0, status))
                        .frame(width: g.size.width * max(0.01, min(1, used ?? 0)))
                }
            }
            .frame(height: 5)
            if let d = detail { Text(d).font(.system(size: 10.5)).foregroundStyle(UI.faint) }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(UI.small).foregroundStyle(UI.dim)
            Spacer()
            Text(v).font(UI.monoSmall).foregroundStyle(UI.text)
        }
    }

    private func resets(_ w: ChatLimits.Window) -> String? {
        guard let r = w.resets else { return nil }
        let s = r.timeIntervalSinceNow
        if s <= 0 { return "Resets now" }
        let h = Int(s) / 3600, m = (Int(s) % 3600) / 60
        let when = h >= 24 ? r.formatted(.dateTime.weekday(.abbreviated).hour().minute()) : nil
        return "Resets " + (when.map { "on \($0)" } ?? (h > 0 ? "in \(h)h \(m)m" : "in \(max(1, m))m"))
    }
}
