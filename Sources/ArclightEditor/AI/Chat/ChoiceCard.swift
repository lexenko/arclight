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
    private struct Preview: Identifiable {
        let option: Int
        let beat: Int
        var id: String { "\(option):\(beat)" }
    }
    @State private var viewing: Preview?
    @FocusState private var commentFocused: Bool

    private var frameNotes: [ChatChoice.FrameNote] { chat.frameNotes.notes(for: choice) }
    private var isBrief: Bool { choice.stage == .brief }
    private var isWorld: Bool { choice.stage == .world }
    private var answered: ChatChoice.Answer? { choice.answer }

    static func shouldShowBody(for choice: ChatChoice) -> Bool {
        choice.stage != .world && !(choice.body ?? "").isEmpty
    }

    static func noteLineLimit(for stage: ChatChoice.Stage, reviewingLooks: Bool) -> Int? {
        if stage == .world { return 2 }
        return reviewingLooks ? nil : 3
    }

    static func feelPlaybackKey(for optionID: String) -> String {
        "\(optionID):feel"
    }
    private var waiting: Bool { answered == nil && chat.transcript.pendingChoice?.id == choice.id }

    // Two landscape options in a narrow sidebar leave about 150 pt for each
    // image. Portrait options can use the height instead and stay side by side.
    static func fitsPair(width: CGFloat, portrait: Bool) -> Bool {
        let image: CGFloat = portrait ? 136 : 224
        return width >= 2 * (image + 16) + 8
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isBrief ? 12 : 9) {
            HStack(spacing: 5) {
                Image(systemName: Self.symbol(choice.stage)).font(.system(size: 9.5, weight: .semibold))
                SmallCapsLabel(choice.stage.label, color: UI.ai)
                Spacer(minLength: 0)
                if let answered, answered.typed { Text("answered below").font(UI.small).foregroundStyle(UI.faint) }
                if hasLiveVisuals {
                    Button {
                        let index = choice.options.firstIndex { picked.contains($0.id) } ?? 0
                        sounds.stop()
                        viewing = Preview(option: index, beat: 0)
                    } label: {
                        Label(isWorld ? "Compare" : "View large", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(UI.small.weight(.medium))
                            .frame(minHeight: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(UI.ai).cursor(.pointingHand)
                    .help("Open the options large and compare them (← → to flip)")
                }
            }
            .foregroundStyle(UI.ai)
            Text(choice.question)
                .font(isBrief || isWorld ? .system(size: 14, weight: .semibold) : UI.font.weight(.medium))
                .lineSpacing(isBrief ? 2 : 0).foregroundStyle(UI.text)
                .fixedSize(horizontal: false, vertical: true)
            if Self.shouldShowBody(for: choice), let body = choice.body {
                if isBrief {
                    ChatMarkdown(text: body, brief: true)
                } else {
                    Text(ChatRow.markdown(body)).font(UI.small).foregroundStyle(UI.label2).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !choice.options.isEmpty {
                ChoiceOptionsGrid(
                    doc: doc, choice: choice, frames: frames, sounds: sounds, picked: picked,
                    waiting: waiting, frameNotes: frameNotes, toggle: toggle, review: review)
            }
            if !frameNotes.isEmpty { noteSummary }
            if let f = sounds.failed { Text(f).font(UI.small).foregroundStyle(UI.danger) }
            if let answered { summary(answered) } else if waiting { controls }
        }
        .padding(isWorld ? 0 : (isBrief ? 13 : 10))
        .background {
            if !isWorld {
                RoundedRectangle(cornerRadius: 10).fill(UI.raised)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(waiting ? UI.ai.opacity(0.45) : UI.border))
            }
        }
        .onChange(of: doc.monitorVolume) { _, volume in sounds.volume = volume }
        .onChange(of: doc.playing) { _, playing in if playing, sounds.active != nil { sounds.stop() } }
        .onChange(of: choice.answer, initial: true) { _, answer in
            picked = ChoiceSelection.initial(for: choice, answer: answer)
        }
        .onDisappear {
            sounds.stop()
            if viewing == nil { frames.cancelAll() }
        }
        .sheet(item: $viewing) { preview in
            ChoiceViewer(
                doc: doc, chat: chat, frames: frames, choice: choice, picked: $picked, comment: $comment,
                waiting: waiting, index: preview.option, toggle: toggle, confirm: confirm, beat: preview.beat)
        }
    }

    private var hasLiveVisuals: Bool {
        choice.options.contains { o in o.visual.map { frames.scene(doc, $0.scene) != nil } ?? false }
    }

    private func toggle(_ id: String) {
        guard waiting else { return }
        withMotion(Motion.snappy) {
            picked = ChoiceSelection.toggling(id, in: picked, for: choice)
        }
    }

    private func review(_ option: ChatChoice.Option, beat: Int) {
        guard let index = choice.options.firstIndex(of: option) else { return }
        sounds.stop()
        viewing = Preview(option: index, beat: beat)
    }

    private var noteSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(frameNotes.enumerated()), id: \.offset) { _, note in
                if let option = choice.storyboardFrame(for: note)?.option {
                    let prefix = choice.options.count > 1 ? "\(option.id) · " : ""
                    Button {
                        review(option, beat: note.beat)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(prefix)Frame \(note.beat + 1)").font(UI.small.weight(.medium)).foregroundStyle(
                                UI.ai)
                            Text(note.text).font(UI.small).foregroundStyle(UI.text)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if waiting { Image(systemName: "pencil").font(UI.small).foregroundStyle(UI.dim) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).cursor(.pointingHand)
                    .help(waiting ? "Edit frame comment" : "View frame")
                }
            }
        }
    }

    private var controls: some View {
        let layout =
            isWorld ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        return layout {
            let hint =
                choice.stage == .storyboard
                ? "Overall feedback (optional)"
                : (isWorld
                    ? "Feedback (optional)"
                    : choice.options.isEmpty ? "What should change? (optional)" : "Add a comment (optional)")
            TextField("", text: $comment, axis: .vertical)
                .accessibilityLabel(hint)
                .overlay(alignment: .leading) {
                    if comment.isEmpty {
                        Text(hint).foregroundStyle(UI.dim).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .textFieldStyle(.plain).font(isBrief ? UI.font : UI.small).lineLimit(1...4)
                .focused($commentFocused)
                .onSubmit {
                    if !isWorld || !picked.isEmpty || !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        confirm()
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(commentFocused ? UI.accent.opacity(0.55) : UI.fieldBorder)
                )
            HStack {
                if !isWorld { Spacer() }
                ChoiceSubmitButton(submission: submission, chat: chat, confirm: confirm)
            }
        }
    }

    private var submission: ChoiceSubmission {
        ChoiceSubmission(choice, picked: picked, comment: comment, hasNotes: !frameNotes.isEmpty)
    }

    private func confirm() {
        let action = submission
        guard waiting, action.enabled, chat.canSubmitChoice else { return }
        sounds.stop()
        viewing = nil
        chat.answer(choice, picked: picked, comment: action.comment)
    }

    private func summary(_ a: ChatChoice.Answer) -> some View {
        let names = a.picked.compactMap { id in choice.options.first { $0.id == id }.map { "\($0.id) · \($0.title)" } }
        let line: String
        if a.typed {
            line = "You answered in the chat."
        } else if !frameNotes.isEmpty {
            line = a.comment.isEmpty ? "Frame feedback sent." : "Overall feedback — \(a.comment)"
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
        case .world: return "globe.americas"
        case .brief: return "text.alignleft"
        case .look: return "paintpalette"
        case .storyboard: return "rectangle.split.3x1"
        case .motion: return "wind"
        case .sound: return "speaker.wave.2"
        }
    }
}
