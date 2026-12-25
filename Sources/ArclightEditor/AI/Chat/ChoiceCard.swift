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
    @State private var hoveredOption: String?
    @State private var roomForPair = false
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
    private var wide: Bool {
        isWorld || choice.options.contains { $0.visual.map { !$0.loop && $0.times.count > 1 } ?? false }
            || choice.options.count == 1
    }

    // Two landscape options in a narrow sidebar leave about 150 pt for each
    // image. Portrait options can use the height instead and stay side by side.
    static func fitsPair(width: CGFloat, portrait: Bool) -> Bool {
        let image: CGFloat = portrait ? 136 : 224
        return width >= 2 * (image + 16) + 8
    }

    private var reviewingLooks: Bool {
        choice.stage == .look && answered == nil && choice.options.contains { $0.visual != nil }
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
                        viewing = Preview(option: index, beat: 0)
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
            if Self.shouldShowBody(for: choice), let body = choice.body {
                if isBrief {
                    ChatMarkdown(text: body, brief: true)
                } else {
                    Text(ChatRow.markdown(body)).font(UI.small).foregroundStyle(UI.label2).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !choice.options.isEmpty {
                let portrait =
                    reviewingLooks
                    && choice.options.allSatisfy { option in
                        guard let v = option.visual else { return false }
                        return ChoiceVisual.aspect(doc, scene: frames.scene(doc, v.scene)) < 1
                    }
                let singleColumn = wide || (reviewingLooks && !roomForPair)
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: singleColumn ? 1 : 2),
                    spacing: 8
                ) {
                    ForEach(choice.options) { option in
                        if let visual = storyboard(option), frames.scene(doc, visual.scene) != nil {
                            VStack(alignment: .leading, spacing: 6) {
                                if choice.options.count == 1 {
                                    Text(option.title).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                                    if let note = option.note, !note.isEmpty {
                                        Text(note).font(UI.small).foregroundStyle(UI.label2)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                storyboardFrames(option, visual)
                                if choice.options.count > 1 { tile(option, showVisual: false) }
                            }
                        } else {
                            tile(option)
                        }
                    }
                }
                .onGeometryChange(for: Bool.self) {
                    Self.fitsPair(width: $0.size.width, portrait: portrait)
                } action: {
                    roomForPair = $0
                }
            }
            if !frameNotes.isEmpty { noteSummary }
            if let f = sounds.failed { Text(f).font(UI.small).foregroundStyle(UI.danger) }
            if let answered { summary(answered) } else if waiting { controls }
        }
        .padding(isBrief ? 13 : 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(waiting ? UI.ai.opacity(0.45) : UI.border))
        .onChange(of: choice.answer, initial: true) { _, answer in
            picked = answer?.picked ?? (choice.options.count == 1 ? [choice.options[0].id] : [])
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

    private func storyboard(_ option: ChatChoice.Option) -> ChatChoice.Visual? {
        guard choice.stage == .storyboard, let v = option.visual, !v.loop, !v.times.isEmpty else { return nil }
        return v
    }

    private func review(_ option: ChatChoice.Option, beat: Int) {
        guard let index = choice.options.firstIndex(of: option) else { return }
        viewing = Preview(option: index, beat: beat)
    }

    private func storyboardFrames(_ option: ChatChoice.Option, _ visual: ChatChoice.Visual) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if waiting && choice.options.count == 1 {
                Label("Click a frame to comment", systemImage: "text.bubble")
                    .font(UI.small).foregroundStyle(UI.label2)
            }
            let column = GridItem(visual.times.count == 1 ? .flexible() : .adaptive(minimum: 80), spacing: 6)
            LazyVGrid(columns: [column], spacing: 6) {
                ForEach(visual.times.indices, id: \.self) { i in
                    let noted = frameNotes.contains { $0.optionID == option.id && $0.beat == i }
                    Button {
                        review(option, beat: i)
                    } label: {
                        VStack(spacing: 4) {
                            ChoiceVisual(
                                doc: doc, frames: frames, visual: visual, playing: false, times: [visual.times[i]])
                            HStack(spacing: 4) {
                                Text("Frame \(i + 1)").font(UI.small)
                                if noted { Image(systemName: "text.bubble.fill").font(.system(size: 10)) }
                            }
                            .foregroundStyle(noted ? UI.ai : UI.label2)
                        }
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(UI.panel))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(noted ? UI.ai : UI.border))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).cursor(.pointingHand)
                    .help(waiting ? "Comment on frame \(i + 1)" : "View frame \(i + 1)")
                    .accessibilityLabel("Frame \(i + 1)" + (noted ? ", has comment" : ""))
                }
            }
        }
    }

    private var noteSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(frameNotes.enumerated()), id: \.offset) { _, note in
                if let option = choice.options.first(where: { $0.id == note.optionID }) {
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

    private func tile(_ o: ChatChoice.Option, showVisual: Bool = true) -> some View {
        let on = picked.contains(o.id)
        let dimmed = answered != nil && !on
        let hasLiveScene = o.visual.map { frames.scene(doc, $0.scene) != nil } ?? false
        return Button {
            toggle(o.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if showVisual, let v = o.visual {
                    if hasLiveScene {
                        let feelKey = Self.feelPlaybackKey(for: o.id)
                        let playing =
                            isWorld
                            ? (sounds.active == feelKey && !sounds.preparing)
                            : (answered == nil || hoveredOption == o.id)
                        ChoiceVisual(
                            doc: doc, frames: frames, visual: v, playing: playing,
                            width: reviewingLooks && !v.loop ? 640 : 320, inspectText: reviewingLooks,
                            moodStripCycle: isWorld
                        )
                        .overlay(alignment: .bottomLeading) {
                            if !isWorld && v.loop && !playing {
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
                                review(o, beat: 0)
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
                        .font(isWorld ? UI.font.weight(.semibold) : UI.small.weight(.semibold))
                        .foregroundStyle(UI.text)
                        .lineLimit(reviewingLooks || isWorld ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let tags = o.tags, !tags.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(on ? UI.ai : UI.label2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(
                                    Capsule().fill(on ? UI.ai.opacity(0.14) : UI.raised)
                                )
                                .overlay(
                                    Capsule().stroke(on ? UI.ai.opacity(0.35) : UI.border, lineWidth: 0.75))
                        }
                    }
                }
                if let n = o.note, !n.isEmpty {
                    Text(n).font(UI.small).foregroundStyle(isWorld ? UI.label2 : UI.dim)
                        .lineLimit(Self.noteLineLimit(for: choice.stage, reviewingLooks: reviewingLooks))
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let so = o.sound {
                    if isWorld {
                        worldFeelControls(o, sound: so)
                    } else {
                        ChoiceSoundButtons(doc: doc, player: sounds, option: o, sound: so) { frames.scene(doc, $0) }
                    }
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

    private func worldFeelControls(_ option: ChatChoice.Option, sound: ChatChoice.Sound) -> some View {
        let key = Self.feelPlaybackKey(for: option.id)
        let active = sounds.active == key
        let preparing = active && sounds.preparing
        return HStack(spacing: 6) {
            Button {
                sounds.toggle(
                    key, sound: sound, scene: sound.scene.flatMap { frames.scene(doc, $0) }, assets: doc.assets,
                    world: true)
            } label: {
                HStack(spacing: 5) {
                    if preparing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: active ? "stop.fill" : "play.fill").font(.system(size: 8.5, weight: .bold))
                    }
                    Text(active ? (preparing ? "Preparing…" : "Stop") : "Preview world")
                        .font(UI.small.weight(.semibold))
                }
                .padding(.horizontal, 10).padding(.vertical, 4.5)
                .background(Capsule().fill(active ? UI.ai : UI.ai.opacity(0.18)))
                .overlay(Capsule().stroke(UI.ai, lineWidth: 1))
                .foregroundStyle(active ? Color.white : UI.ai)
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help("Play this world's sound motif while crossfading its mood frames")

            Spacer(minLength: 0)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 7) {
            let hint =
                choice.stage == .storyboard
                ? "Overall feedback (optional)"
                : (choice.options.isEmpty ? "What should change? (optional)" : "Add a comment (optional)")
            TextField("", text: $comment, axis: .vertical)
                .accessibilityLabel(hint)
                .overlay(alignment: .leading) {
                    if comment.isEmpty {
                        Text(hint).foregroundStyle(UI.dim).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .textFieldStyle(.plain).font(isBrief ? UI.font : UI.small).lineLimit(1...4)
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
                Button(submission.title, action: confirm).buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!submission.enabled)
            }
        }
    }

    private var submission: ChoiceSubmission {
        ChoiceSubmission(choice, picked: picked, comment: comment, hasNotes: !frameNotes.isEmpty)
    }

    private func confirm() {
        let action = submission
        guard waiting, action.enabled else { return }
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

/// The sidebar and large viewer submit the same selection and feedback.
struct ChoiceSubmission {
    let comment: String
    let enabled: Bool
    let title: String

    init(_ choice: ChatChoice, picked: [String], comment: String, hasNotes: Bool) {
        let trimmed = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if choice.stage == .world, picked.isEmpty, trimmed.isEmpty, !hasNotes {
            title = "Try new worlds"
            self.comment = "Show me different worlds with new situations and a different sound."
            enabled = true
            return
        }
        self.comment = trimmed
        enabled = choice.options.isEmpty || !picked.isEmpty || !self.comment.isEmpty || hasNotes
        if hasNotes {
            title = "Send feedback"
        } else if choice.options.count <= 1 {
            title = self.comment.isEmpty ? "Looks right" : "Send changes"
        } else if picked.isEmpty {
            title = self.comment.isEmpty ? (choice.multiple ? "Pick options" : "Pick one") : "Send comment"
        } else {
            title = picked.count == 1 ? "Go with \(picked[0])" : "Go with these"
        }
    }
}
