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
    @State var isOpen = false
    @State private var hover = false

    static func milestones(_ steps: [ChatItem]) -> [String] {
        StudioProgress.recent(steps)
    }

    static func == (a: Self, b: Self) -> Bool {
        a.live == b.live && a.steps == b.steps && a.plan == b.plan
    }

    var body: some View {
        let failed = steps.filter { $0.kind == .tool && $0.ok == false }.count
        let milestones = Self.milestones(steps)
        let summary = title(failed: failed, milestone: milestones.last)
        VStack(alignment: .leading, spacing: 5) {
            if live { ChatStudioUpdate(plan: plan, results: milestones) }
            Button {
                withMotion(Motion.snappy) { isOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                    if failed > 0 {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(UI.warning)
                    }
                    Text(summary).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    if live, let start = steps.first?.created {
                        SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { tick in
                            Text(Self.duration(max(0, tick.date.timeIntervalSince(start))))
                                .monospacedDigit()
                        }
                    }
                }
                .font(UI.small).foregroundStyle(failed > 0 ? UI.warning : hover || live ? UI.label2 : UI.dim)
                .padding(.horizontal, 4).frame(height: 24)
                .background(hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
            .help(summary + (isOpen ? " · Hide steps" : " · Show steps"))
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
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
    }

    private func title(failed: Int, milestone: String?) -> String {
        let tools = steps.filter { $0.kind == .tool }
        if failed > 0 { return "\(failed) failed · Show details" }
        if live {
            if tools.isEmpty { return "Thinking details" }
            return tools.count == 1 ? "1 action" : "\(tools.count) actions"
        }
        if let milestone { return milestone }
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
                            .help(m)
                    }
                    if let d = author {
                        Text(d.formatted(date: .omitted, time: .shortened)).font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(UI.faint)
                    }
                    Spacer(minLength: 0)
                    copyButton(visible: copyShown)
                }
                .padding(.bottom, 2)
            }
            if let turn, let calls = turn.codexCustomCalls, calls > 0, turn.tools == 0 {
                Label("\(calls) Codex tool call\(calls == 1 ? "" : "s")", systemImage: "terminal")
                    .font(UI.small).foregroundStyle(UI.dim)
                    .help(
                        "Codex recorded these calls without streaming their details. They may be general tools outside Arclight."
                    )
            }
            HStack(alignment: .top, spacing: 6) {
                ChatMarkdown(text: text, live: live)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Reserve the action while streaming so hover and completion never rewrap the text.
                if !showsAuthor { copyButton(visible: copyShown) }
            }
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
        .help(author?.formatted(date: .omitted, time: .standard) ?? "")
    }

    private func copyButton(visible: Bool) -> some View {
        CopyIconButton(
            help: "Copy message",
            showLabelWhenCopied: showsAuthor,
            onCopiedChange: { copyConfirming = $0 }
        ) {
            ChatRow.copy(text)
        }
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .animation(Motion.animation(UI.fade), value: visible)
    }
}
