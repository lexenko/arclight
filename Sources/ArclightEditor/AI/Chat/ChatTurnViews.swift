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
    var plan: ChatPlan? = nil
    @State private var userOpen: Bool?
    @State private var hover = false

    private var isOpen: Bool {
        userOpen ?? (live && steps.count <= 2 && !steps.contains { ChatToolNames.plain($0.tool ?? "") == "guide" })
    }

    static func milestones(_ steps: [ChatItem]) -> [String] {
        StudioProgress.recent(steps)
    }

    static func == (a: Self, b: Self) -> Bool {
        a.live == b.live && a.steps == b.steps && a.plan == b.plan
    }

    var body: some View {
        let failed = steps.filter { $0.kind == .tool && $0.ok == false }.count
        let current = live ? steps.last(where: { $0.kind == .tool && $0.ok == nil }) : nil
        let milestones = Self.milestones(steps)
        VStack(alignment: .leading, spacing: 6) {
            if live { ChatStudioUpdate(plan: plan, results: milestones) }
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
                    if live, let start = steps.first?.created {
                        SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { tick in
                            Text(Self.duration(max(0, tick.date.timeIntervalSince(start))))
                                .font(UI.small.monospacedDigit()).foregroundStyle(UI.dim)
                        }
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
            if live && !isOpen, let latest = steps.last(where: { $0.ok == true && $0.image != nil }),
                let image = ChatImageCache.image(latest)
            {
                ChatToolImage(image: image, title: ChatToolNames.action(latest, live: false), maxHeight: 130)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(steps) { step in
                        if step.kind == .thinking {
                            ChatThinkingRow(
                                item: step, live: live && step.id == steps.last?.id && step.duration == nil)
                        } else {
                            ChatToolRow(item: step)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 9)
                // Draw the rule at the measured height of the rows.
                .background(alignment: .leading) {
                    Rectangle().fill(UI.border.opacity(0.85)).frame(width: 1)
                }
                .padding(.leading, 16)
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
            if ChatToolNames.plain(c.tool ?? "") == "guide" { return ChatToolNames.action(c, live: true) + "…" }
            return ChatToolNames.action(c, live: true) + "…" + (tools.count > 1 ? "  ·  step \(tools.count)" : "")
        }
        if live && tools.isEmpty { return plan?.current == nil ? "Thinking…" : "In progress" }
        if live {
            if failed > 0 { return "\(failed) failed · Show details" }
            if let active = plan?.activeIndex, let plan { return "Step \(active + 1) of \(plan.steps.count) · Details" }
            return "In progress · Details"
        }
        if failed > 0 { return "\(failed) failed · Show details" }
        if let last = Self.milestones(steps).last { return last }
        if tools.isEmpty { return Self.span(steps).map { "Thought for " + Self.duration($0) } ?? "Details" }
        let research = [
            "guide", "sound_search", "scene_get", "project_get", "font_list", "asset_list",
            "image_status", "editor_state", "script_get", "style_get", "sound_notes", "note_list",
        ]
        if tools.allSatisfy({ research.contains(ChatToolNames.plain($0.tool ?? "")) }) {
            return "Project and references"
        }
        return tools.last(where: { $0.ok == true }).map { ChatToolNames.action($0, live: false) } ?? "Details"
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
    let text: String
    let live: Bool
    var author: Date? = nil
    var showsAuthor = false
    var model: String? = nil
    var turn: ChatTurn?
    @State private var hover = false
    @State private var copyConfirming = false

    var body: some View {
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
                    Spacer(minLength: 0)
                    CopyIconButton(help: "Copy message", onCopiedChange: { copyConfirming = $0 }) {
                        ChatRow.copy(text)
                    }
                    .opacity(copyShown ? 1 : 0)
                    .allowsHitTesting(copyShown)
                    .animation(Motion.animation(UI.fade), value: copyShown)
                }
                .padding(.bottom, 2)
            }
            if showsAuthor, let turn, let calls = turn.codexCustomCalls, calls > 0, turn.tools == 0 {
                Label("\(calls) Codex tool call\(calls == 1 ? "" : "s")", systemImage: "terminal")
                    .font(UI.small).foregroundStyle(UI.dim)
                    .help(
                        "Codex recorded these calls without streaming their details. They may be general tools outside Arclight."
                    )
            }
            ChatMarkdown(text: text, live: live)
            if let turn {
                ChatTurnFooter(turn: turn)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button("Copy Message") { ChatRow.copy(text) }
        }
    }
}
