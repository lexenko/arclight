import ArclightCore
import SwiftUI

struct ChoiceOptionsGrid: View {
    let doc: EditorDocument
    let choice: ChatChoice
    @ObservedObject var frames: ChoiceFrames
    @ObservedObject var sounds: ChoiceSoundPlayer
    let picked: [String]
    let waiting: Bool
    let frameNotes: [ChatChoice.FrameNote]
    let toggle: (String) -> Void
    let review: (ChatChoice.Option, Int) -> Void

    @State private var hoveredOption: String?
    @State private var roomForPair = false
    private var isWorld: Bool { choice.stage == .world }
    private var answered: ChatChoice.Answer? { choice.answer }
    private var wide: Bool {
        choice.options.contains { $0.visual.map { !$0.loop && $0.times.count > 1 } ?? false }
            || choice.options.count == 1
    }
    private var reviewingLooks: Bool {
        choice.stage == .look && answered == nil && choice.options.contains { $0.visual != nil }
    }

    var body: some View {
        let portrait =
            reviewingLooks
            && choice.options.allSatisfy { option in
                guard let v = option.visual else { return false }
                return ChoiceVisual.aspect(doc, scene: frames.scene(doc, v.scene)) < 1
            }
        let singleColumn =
            isWorld ? !roomForPair || choice.options.count == 3 : wide || (reviewingLooks && !roomForPair)
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: singleColumn ? 1 : 2),
            spacing: 8
        ) {
            ForEach(choice.options) { option in
                if isWorld {
                    WorldOptionView(
                        doc: doc, option: option, frames: frames, sounds: sounds,
                        selected: picked.contains(option.id), waiting: waiting,
                        pick: { toggle(option.id) }, inspect: { review(option, $0) })
                } else if let visual = storyboard(option), frames.scene(doc, visual.scene) != nil {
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
            ChoiceCard.fitsPair(width: $0.size.width, portrait: portrait)
        } action: {
            roomForPair = $0
        }
    }

    private func storyboard(_ option: ChatChoice.Option) -> ChatChoice.Visual? {
        guard choice.stage == .storyboard, let v = option.visual, !v.loop, !v.times.isEmpty else { return nil }
        return v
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
                        review(option, i)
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

    private func tile(_ o: ChatChoice.Option, showVisual: Bool = true) -> some View {
        let on = picked.contains(o.id)
        let dimmed = answered != nil && !on
        return Button {
            toggle(o.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if showVisual, let v = o.visual {
                    preview(o, visual: v)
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
                        .lineLimit(reviewingLooks ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let tags = o.tags, !tags.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(tags.indices, id: \.self) { index in
                            Text(tags[index])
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
                    Text(n).font(UI.small).foregroundStyle(UI.dim)
                        .lineLimit(ChoiceCard.noteLineLimit(for: choice.stage, reviewingLooks: reviewingLooks))
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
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

    @ViewBuilder private func preview(_ o: ChatChoice.Option, visual v: ChatChoice.Visual) -> some View {
        if frames.scene(doc, v.scene) != nil {
            let playing = answered == nil || hoveredOption == o.id
            ChoiceVisual(
                doc: doc, frames: frames, visual: v, playing: playing,
                width: reviewingLooks && !v.loop ? 640 : 320, inspectText: reviewingLooks
            )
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
                    review(o, 0)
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
}
