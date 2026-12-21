import ArclightCore
import SwiftUI

struct ChoiceCard: View {
    let doc: EditorDocument
    let chat: ChatController
    let choice: ChatChoice
    var running: Bool = false
    @StateObject private var frames = ChoiceFrames()
    @StateObject private var sounds = ChoiceSoundPlayer()
    @State private var picked: [String] = []
    @State private var comment = ""
    @State private var viewing: Int?
    @State private var hoveredOption: String?
    @FocusState private var commentFocused: Bool

    private var answered: ChatChoice.Answer? { choice.answer }
    private var waiting: Bool { answered == nil && chat.transcript.pendingChoice?.id == choice.id }
    private var wide: Bool {
        choice.options.contains { $0.visual.map { !$0.loop && $0.times.count > 1 } ?? false }
            || choice.options.count == 1
    }

    private var isBrief: Bool { choice.stage == .brief }

    var body: some View {
        VStack(alignment: .leading, spacing: isBrief ? 12 : 9) {
            HStack(spacing: 5) {
                Image(systemName: Self.symbol(choice.stage)).font(.system(size: 9.5, weight: .semibold))
                SmallCapsLabel(choice.stage.label, color: UI.ai)
                Spacer(minLength: 0)
                if let answered, answered.typed { Text("answered below").font(UI.small).foregroundStyle(UI.faint) }
                if hasLiveVisuals {
                    Button {
                        viewing = max(0, choice.options.firstIndex { picked.contains($0.id) } ?? 0)
                    } label: {
                        Label("View large", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(UI.small.weight(.medium))
                    }
                    .buttonStyle(.plain).foregroundStyle(UI.ai).cursor(.pointingHand)
                    .help("Open the options large and compare them (← → to flip)")
                }
            }
            .foregroundStyle(UI.ai)
            Text(choice.question)
                .font(isBrief ? .system(size: 14, weight: .semibold) : UI.font.weight(.medium))
                .lineSpacing(isBrief ? 2 : 0).foregroundStyle(UI.text)
                .fixedSize(horizontal: false, vertical: true)
            if let body = choice.body, !body.isEmpty {
                if isBrief {
                    ChatMarkdown(text: body, brief: true)
                } else {
                    Text(ChatRow.markdown(body)).font(UI.small).foregroundStyle(UI.label2).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !choice.options.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: wide ? 1 : 2),
                    spacing: 8
                ) {
                    ForEach(choice.options) { tile($0) }
                }
            }
            if let f = sounds.failed { Text(f).font(UI.small).foregroundStyle(UI.danger) }
            if let answered { summary(answered) } else if waiting { controls }
        }
        .padding(isBrief ? 12 : 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(waiting ? UI.ai.opacity(0.45) : UI.border))
        .onAppear {
            if let answered {
                picked = answered.picked
            } else if choice.options.count == 1, let sole = choice.options.first {
                picked = [sole.id]
            } else {
                picked = []
            }
        }
        .onChange(of: choice.answer) { _, next in
            if let next { picked = next.picked }
        }
        .onDisappear {
            sounds.stop()
            if viewing == nil { frames.cancelAll() }
        }
        .sheet(
            isPresented: Binding(get: { viewing != nil }, set: { if !$0 { viewing = nil } })
        ) {
            ChoiceViewer(
                doc: doc, chat: chat, frames: frames, choice: choice, picked: $picked, comment: $comment,
                waiting: waiting, index: viewing ?? 0, toggle: toggle, confirm: confirm)
        }
    }

    private var hasLiveVisuals: Bool {
        choice.options.contains { o in o.visual.map { frames.scene(doc, $0.scene) != nil } ?? false }
    }

    private func toggle(_ id: String) {
        guard waiting else { return }
        withMotion(Motion.snappy) {
            if choice.options.count == 1 {
                picked = [id]
            } else if picked.contains(id) {
                picked.removeAll { $0 == id }
            } else if choice.multiple {
                picked.append(id)
            } else {
                picked = [id]
            }
        }
    }

    private func tile(_ o: ChatChoice.Option) -> some View {
        let on = picked.contains(o.id)
        let dimmed = answered != nil && !on
        let hasLiveScene = o.visual.map { frames.scene(doc, $0.scene) != nil } ?? false
        return Button {
            toggle(o.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let v = o.visual {
                    if hasLiveScene {
                        let playing = answered == nil || hoveredOption == o.id
                        ChoiceVisual(doc: doc, frames: frames, visual: v, playing: playing)
                            .overlay(alignment: .bottomLeading) {
                                if v.loop && !playing {
                                    HStack(spacing: 3) {
                                        Image(systemName: "play.fill").font(.system(size: 7.5, weight: .bold))
                                        Text("Hover to play").font(.system(size: 9.5, weight: .medium))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Capsule().fill(.black.opacity(0.58)))
                                    .padding(5)
                                    .allowsHitTesting(false)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    viewing = choice.options.firstIndex(of: o)
                                } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                        .frame(width: 20, height: 20)
                                        .background(Circle().fill(.black.opacity(0.55)))
                                }
                                .buttonStyle(.plain).padding(5).cursor(.pointingHand).help("View large")
                            }
                            .onHover { inside in
                                hoveredOption = inside ? o.id : (hoveredOption == o.id ? nil : hoveredOption)
                            }
                    } else if answered == nil {
                        HStack(spacing: 5) {
                            Image(systemName: "film").font(.system(size: 10))
                            Text("Preview unavailable").font(UI.small)
                        }
                        .foregroundStyle(UI.faint)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 4).fill(UI.field))
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(o.id)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(on ? UI.ai : UI.dim)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(on ? UI.ai.opacity(0.16) : UI.raised))
                        .fixedSize()
                    Text(o.title)
                        .font(UI.small.weight(.semibold))
                        .foregroundStyle(UI.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let n = o.note, !n.isEmpty {
                    Text(n).font(UI.small).foregroundStyle(UI.dim).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let so = o.sound {
                    ChoiceSoundButtons(doc: doc, player: sounds, option: o, sound: so) { frames.scene(doc, $0) }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? UI.ai.opacity(0.10) : UI.panel))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? UI.ai : UI.border, lineWidth: on ? 1.5 : 1))
            .opacity(dimmed ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .cursor(waiting ? .pointingHand : .arrow)
        .help(waiting ? "Pick \(o.title)" : o.title)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField(
                choice.options.isEmpty ? "What should change? (optional)" : "Add a comment (optional)", text: $comment,
                axis: .vertical
            )
            .textFieldStyle(.plain).font(UI.small).lineLimit(1...4)
            .focused($commentFocused)
            .onSubmit(confirm)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(commentFocused ? UI.accent.opacity(0.55) : UI.fieldBorder)
            )
            HStack {
                Spacer()
                Button(buttonTitle, action: confirm).buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!canConfirm)
            }
        }
    }

    private var trimmed: String { comment.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canConfirm: Bool { choice.options.isEmpty || !picked.isEmpty || !trimmed.isEmpty }

    private var buttonTitle: String {
        if choice.options.isEmpty { return trimmed.isEmpty ? "Looks right" : "Send changes" }
        if choice.options.count == 1 { return trimmed.isEmpty ? "Looks right" : "Send changes" }
        if picked.isEmpty { return trimmed.isEmpty ? (choice.multiple ? "Pick options" : "Pick one") : "Send comment" }
        if picked.count == 1, let o = choice.options.first(where: { $0.id == picked[0] }) { return "Go with \(o.id)" }
        return "Go with these"
    }

    private func confirm() {
        guard canConfirm, waiting else { return }
        viewing = nil
        chat.answer(choice, picked: picked, comment: trimmed)
    }

    private func summary(_ a: ChatChoice.Answer) -> some View {
        let names = a.picked.compactMap { id in choice.options.first { $0.id == id }.map { "\($0.id) · \($0.title)" } }
        let line: String
        if a.typed {
            line = "You answered in the chat."
        } else if choice.options.isEmpty {
            line = a.comment.isEmpty ? "You confirmed it." : "You asked for changes: \(a.comment)"
        } else {
            line =
                (names.isEmpty ? "No pick." : "You picked \(names.joined(separator: ", ")).")
                + (a.comment.isEmpty ? "" : " “\(a.comment)”")
        }
        return HStack(alignment: .top, spacing: 5) {
            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.success)
                .padding(.top, 2)
            Text(line).font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func symbol(_ s: ChatChoice.Stage) -> String {
        switch s {
        case .brief: return "text.alignleft"
        case .look: return "paintpalette"
        case .storyboard: return "rectangle.split.3x1"
        case .motion: return "wind"
        case .sound: return "speaker.wave.2"
        }
    }
}
