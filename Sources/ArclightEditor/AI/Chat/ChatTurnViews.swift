import ArclightCore
import SwiftUI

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
                    Text(title(current, failed: failed)).font(UI.small).foregroundStyle(
                        live || hover ? UI.label2 : UI.dim
                    )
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
            return ChatToolNames.action(c, live: true) + "…" + (tools.count > 1 ? "  ·  step \(tools.count)" : "")
        }
        var s = Self.span(steps).map { "Worked for " + Self.duration($0) } ?? (tools.isEmpty ? "Thought" : "Worked")
        if !tools.isEmpty {
            var seen: [String] = []
            for t in tools {
                let d = ChatToolNames.action(t, live: false)
                if !seen.contains(d) { seen.append(d) }
            }
            s +=
                " · \(tools.count) step\(tools.count == 1 ? "" : "s"): "
                + seen.prefix(3).map { $0.prefix(1).lowercased() + $0.dropFirst() }.joined(separator: ", ")
            if seen.count > 3 { s += "…" }
        }
        if failed > 0 { s += " · \(failed) failed" }
        return s
    }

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

struct ChatAssistantRow: View {
    @Environment(\.notePresenter) var notes
    @Environment(\.quoteChat) private var quoteChat
    let text: String
    let live: Bool
    var author: Date? = nil
    var showsAuthor = false
    var model: String? = nil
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
            HStack(spacing: 6) {
                if let turn {
                    TurnOutcomeBadge(outcome: turn.outcome)
                    ChatTurnFooter(turn: turn, includeOutcome: false)
                        .opacity(statsShown ? 1 : 0)
                        .offset(y: statsShown ? 0 : 2)
                        .animation(Motion.animation(UI.fade), value: statsShown)
                }
                Spacer(minLength: 0)
                if !live, let quoteChat {
                    Button {
                        notes?.begin(quoteChat, ["“" + text + "”"])
                    } label: {
                        Label("Quote", systemImage: "quote.opening").font(UI.small)
                    }.buttonStyle(PillButtonStyle(compact: true)).fixedSize().help("Quote in reply")
                }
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
        .contextMenu {
            Button("Quote in reply") { if let quoteChat { notes?.begin(quoteChat, ["“" + text + "”"]) } };
            Button("Copy Message") { ChatRow.copy(text) }
        }
    }
}
