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

    /// Use the plan the agent actually sent, and only credit successful calls.
    static func milestones(_ steps: [ChatItem]) -> [String] {
        var result: [String] = []
        for step in steps where step.kind == .tool && step.ok == true {
            let name = ChatToolNames.plain(step.tool ?? "")
            guard
                [
                    "scene_create", "scene_apply", "scene_refit", "render_frames", "layout_check",
                    "audio_listen", "sound_phrase", "sound_score", "sound_fit", "sound_sketch", "mix_check",
                    "review_cut", "export", "asset_import", "image_generate",
                ].contains(name)
            else { continue }
            let label = ChatToolNames.action(step, live: false)
            result.removeAll { $0 == label }
            result.append(label)
        }
        return Array(result.suffix(3))
    }

    static func == (a: Self, b: Self) -> Bool {
        a.live == b.live && a.steps == b.steps && a.plan == b.plan
    }

    var body: some View {
        let failed = steps.filter { $0.kind == .tool && $0.ok == false }.count
        let current = live ? steps.last(where: { $0.kind == .tool && $0.ok == nil }) : nil
        let milestones = Self.milestones(steps)
        VStack(alignment: .leading, spacing: 6) {
            if live, let plan, let index = plan.activeIndex {
                VStack(alignment: .leading, spacing: 5) {
                    Label(plan.steps[index].title, systemImage: "circle.dotted")
                        .font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    if let note = plan.steps[index].note, !note.isEmpty {
                        Text(note).font(UI.small).foregroundStyle(UI.label2)
                    }
                    if !milestones.isEmpty {
                        Text(milestones.joined(separator: " · ")).font(UI.small).foregroundStyle(UI.label2)
                    }
                    if let next = plan.steps.dropFirst(index + 1).first(where: { $0.status == .pending }) {
                        Text("Next · " + next.title).font(UI.small).foregroundStyle(UI.dim)
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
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
        if live && tools.isEmpty { return "Thinking…" }
        if live { return failed > 0 ? "Working · \(failed) failed" : "Working · \(tools.count) steps" }
        let finished = Self.milestones(steps)
        if !finished.isEmpty {
            return finished.joined(separator: " · ") + (failed > 0 ? " · \(failed) failed" : "")
        }
        var s = Self.span(steps).map { "Worked for " + Self.duration($0) } ?? (tools.isEmpty ? "Thought" : "Worked")
        if !tools.isEmpty {
            var seen: [String] = []
            for t in tools where t.ok == true {
                let d = ChatToolNames.action(t, live: false)
                if !seen.contains(d) { seen.append(d) }
            }
            if !seen.isEmpty {
                s +=
                    " · \(tools.count) step\(tools.count == 1 ? "" : "s"): "
                    + seen.prefix(3).map { $0.prefix(1).lowercased() + $0.dropFirst() }.joined(separator: ", ")
                if seen.count > 3 { s += "…" }
            }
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
