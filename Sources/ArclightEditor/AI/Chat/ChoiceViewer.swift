import ArclightCore
import SwiftUI

struct ChoiceViewer: View {
    let doc: EditorDocument
    let chat: ChatController
    @ObservedObject var frames: ChoiceFrames
    @StateObject private var sounds = ChoiceSoundPlayer()
    let choice: ChatChoice
    @Binding var picked: [String]
    @Binding var comment: String
    let waiting: Bool
    @State var index: Int
    let toggle: (String) -> Void
    let confirm: () -> Void
    @State var beat: Int = 0
    @FocusState private var stageFocused: Bool
    @FocusState private var frameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var options: [ChatChoice.Option] { choice.options }
    private var current: ChatChoice.Option? { options.indices.contains(index) ? options[index] : nil }
    private var beats: [Double] { current?.visual.map { $0.loop ? [] : $0.times } ?? [] }
    private var reviewing: Bool { choice.stage == .storyboard && !beats.isEmpty }
    private var notes: [ChatChoice.FrameNote] { chat.frameNotes.notes(for: choice) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(UI.border)
            stage.focusable().focusEffectDisabled().focused($stageFocused)
                .onKeyPress(.leftArrow) {
                    step(-1); return .handled
                }
                .onKeyPress(.rightArrow) {
                    step(1); return .handled
                }
                .onKeyPress(.space) {
                    if let c = current { toggle(c.id) }
                    return .handled
                }
                .onKeyPress(.return) {
                    if reviewing && waiting { frameFocused = true } else if waiting && submission.enabled { confirm() }
                    return .handled
                }
            if reviewing, beats.count > 1 { beatStrip }
            info
            if reviewing, let current, beats.indices.contains(beat) {
                frameEditor(current, frame: beat, time: beats[beat])
                    .id("\(index):\(beat)")
            }
            if waiting || !reviewing || options.count > 1 {
                Divider().overlay(UI.border)
                footer
            }
        }
        .frame(minWidth: 880, idealWidth: 1180, minHeight: 640, idealHeight: 820)
        .background(UI.panel)
        .onAppear { stageFocused = true }
        .onChange(of: index) { _, _ in
            beat = 0
            sounds.stop()
        }
        .onDisappear { sounds.stop() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: ChoiceCard.symbol(choice.stage)).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.ai)
            SmallCapsLabel(choice.stage.label, color: UI.ai)
            Text(choice.question).font(.system(size: 14, weight: .medium)).foregroundStyle(UI.text).lineLimit(1)
            Spacer(minLength: 8)
            if options.count > 1 {
                Text("\(index + 1) of \(options.count)").font(UI.monoSmall).foregroundStyle(UI.faint)
            }
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(PillButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }

    private var stage: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", -1)
            ZStack {
                if let v = current?.visual {
                    ChoiceVisual(
                        doc: doc, frames: frames, visual: v, playing: true, width: v.loop ? 960 : 1600,
                        times: beats.count > 1 ? [beats[min(beat, beats.count - 1)]] : nil
                    )
                    .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
                    .id("\(index):\(beat)")
                    .transition(.opacity)
                } else if let c = current {
                    Text(c.title).font(.system(size: 28, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            arrow("chevron.right", 1)
        }
        .background(Color(white: 0.07))
        .overlay(alignment: .bottom) { if !reviewing, beats.count > 1 { beatStrip } }
    }

    private func arrow(_ symbol: String, _ d: Int) -> some View {
        let enabled = options.count > 1 || beats.indices.contains(beat + d)
        return Button {
            step(d)
            stageFocused = true
        } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 44, height: 80).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0).disabled(!enabled).cursor(.pointingHand)
    }

    private var beatStrip: some View {
        HStack(spacing: 6) {
            ForEach(Array(beats.enumerated()), id: \.offset) { i, t in
                if let current, let v = current.visual {
                    let noted = notes.contains { $0.optionID == current.id && $0.beat == i }
                    Button {
                        withMotion(UI.fade) { beat = i }
                        stageFocused = true
                    } label: {
                        VStack(spacing: 4) {
                            ChoiceVisual(doc: doc, frames: frames, visual: v, playing: false, width: 320, times: [t])
                                .frame(width: 96, height: 54)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4).stroke(i == beat ? UI.ai : .clear, lineWidth: 2)
                                )
                                .opacity(i == beat || noted ? 1 : 0.6)
                            if reviewing {
                                HStack(spacing: 4) {
                                    Text("Frame \(i + 1)").font(UI.small)
                                    if noted { Image(systemName: "text.bubble.fill").font(.system(size: 10)) }
                                }
                                .foregroundStyle(i == beat || noted ? UI.ai : UI.label2)
                            }
                        }
                    }
                    .buttonStyle(.plain).cursor(.pointingHand).help("Frame \(i + 1)")
                    .accessibilityLabel("Frame \(i + 1)" + (noted ? ", has comment" : ""))
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(reviewing ? 0 : 0.5)))
        .padding(.bottom, reviewing ? 0 : 12)
    }

    @ViewBuilder
    private func frameEditor(_ option: ChatChoice.Option, frame: Int, time: Double) -> some View {
        // Capture the frame here so ending a text edit after navigation still writes to its original frame.
        let text = Binding<String>(
            get: { chat.frameNotes.text(for: choice, option: option.id, beat: frame) },
            set: { chat.frameNotes.set($0, for: choice, option: option.id, beat: frame) })
        if waiting || !text.wrappedValue.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Label("Frame \(frame + 1)", systemImage: "text.bubble")
                    .font(UI.font.weight(.medium)).foregroundStyle(UI.ai)
                Text(String(format: "%.2fs", time)).font(UI.monoSmall).foregroundStyle(UI.label2)
                if waiting {
                    TextField("Comment on this frame", text: text, axis: .vertical)
                        .textFieldStyle(.plain).font(UI.font).foregroundStyle(UI.text).lineLimit(1...4)
                        .focused($frameFocused)
                        .onSubmit { stageFocused = true }
                        .padding(9).background(UI.field, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(frameFocused ? UI.ai : UI.fieldBorder))
                        .accessibilityLabel("Comment on frame \(frame + 1)")
                    if !text.wrappedValue.isEmpty {
                        IconButton(symbol: "xmark", help: "Clear frame comment") { text.wrappedValue = "" }
                            .accessibilityLabel("Clear frame comment")
                    }
                } else {
                    ScrollView {
                        Text(text.wrappedValue).font(UI.font).foregroundStyle(UI.text).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 72)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
        }
    }

    private var info: some View {
        HStack(alignment: .top, spacing: 12) {
            if let c = current {
                Text(c.id).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(UI.ai)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(UI.ai.opacity(0.12)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
                    if let tags = c.tags, !tags.isEmpty {
                        FlowLayout(spacing: 4) {
                            ForEach(tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(UI.label2)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Capsule().fill(UI.raised))
                                    .overlay(Capsule().stroke(UI.border, lineWidth: 0.75))
                            }
                        }
                    }
                    if let n = c.note, !n.isEmpty {
                        Text(n).font(UI.font).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                    }
                    if let so = c.sound {
                        ChoiceSoundButtons(
                            doc: doc, player: sounds, option: c, sound: so, world: choice.stage == .world
                        ) { frames.scene(doc, $0) }
                        .padding(.top, 2)
                    }
                    if !reviewing, beats.count > 1 {
                        Text("Beat \(beat + 1) of \(beats.count)").font(UI.small).foregroundStyle(UI.faint)
                    }
                }
                Spacer(minLength: 8)
                if waiting, !reviewing || options.count > 1 {
                    let on = picked.contains(c.id)
                    Button {
                        toggle(c.id)
                    } label: {
                        Label(on ? "Picked" : "Pick \(c.id)", systemImage: on ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(PillButtonStyle(primary: on))
                    .help("Space")
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if !reviewing || options.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { i, o in thumb(i, o) }
                    }
                    .padding(.vertical, 2)
                }
            }
            if waiting {
                TextField(
                    reviewing ? "Overall feedback (optional)" : "Comment (optional)", text: $comment, axis: .vertical
                )
                .textFieldStyle(.plain).font(UI.small).lineLimit(1...3)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.fieldBorder))
                .frame(width: reviewing && options.count == 1 ? nil : 240)
                if !notes.isEmpty {
                    Text(notes.count == 1 ? "1 frame comment" : "\(notes.count) frame comments")
                        .font(UI.small).foregroundStyle(UI.label2)
                }
                Button(submission.title, action: confirm).buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!submission.enabled)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func thumb(_ i: Int, _ o: ChatChoice.Option) -> some View {
        let on = picked.contains(o.id)
        return Button {
            withMotion(UI.fade) { index = i }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if let v = o.visual {
                    ChoiceVisual(
                        doc: doc, frames: frames, visual: v, playing: false, width: 320, times: [v.times.first ?? 0])
                }
                HStack(spacing: 4) {
                    Text(o.id).font(UI.monoSmall).foregroundStyle(on ? UI.ai : UI.faint)
                    Text(o.title).font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                    if notes.contains(where: { $0.optionID == o.id }) {
                        Image(systemName: "text.bubble.fill").font(.system(size: 10)).foregroundStyle(UI.ai)
                    }
                    if on {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.ai)
                    }
                }
            }
            .frame(width: 120)
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 7).fill(i == index ? UI.selected : .clear))
            .overlay(
                RoundedRectangle(cornerRadius: 7).stroke(on ? UI.ai : (i == index ? UI.border : .clear), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain).cursor(.pointingHand)
    }

    private func step(_ d: Int) {
        withMotion(UI.fade) {
            if beats.count > 1, beats.indices.contains(beat + d) {
                beat += d
            } else if options.count > 1 {
                index = (index + d + options.count) % options.count
            }
        }
    }

    private var submission: ChoiceSubmission {
        ChoiceSubmission(choice, picked: picked, comment: comment, hasNotes: !notes.isEmpty)
    }
}
