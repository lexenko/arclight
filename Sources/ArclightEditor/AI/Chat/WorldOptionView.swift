import ArclightCore
import SwiftUI

/// Selection, playback and opening a frame are independent. Keep the filmstrip
/// in place during playback so switching between worlds never moves a button.
struct WorldOptionView: View {
    let doc: EditorDocument
    let option: ChatChoice.Option
    @ObservedObject var frames: ChoiceFrames
    @ObservedObject var sounds: ChoiceSoundPlayer
    let selected: Bool
    let waiting: Bool
    let pick: () -> Void
    let inspect: (Int) -> Void
    @State private var hovering = false
    @State private var started: Date?

    private var active: Bool { sounds.active == ChoiceCard.feelPlaybackKey(for: option.id) }
    private var playing: Bool { active && !sounds.preparing }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if waiting {
                    Button(action: pick) { title }
                        .buttonStyle(.plain).cursor(.pointingHand)
                        .onHover { hovering = $0 }
                        .accessibilityLabel("Choose \(option.id), \(option.title)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(selected ? "Clear this choice" : "Choose \(option.title)")
                } else {
                    title
                }
                if let sound = option.sound { preview(sound) }
            }
            if let visual = option.visual {
                strip(visual)
            }
            if let tags = option.tags, !tags.isEmpty {
                let line = tags.joined(separator: "  ·  ")
                Text(line).font(UI.small.weight(.medium)).foregroundStyle(UI.ai)
                    .lineLimit(1).help(line)
            }
            if let note = option.note, !note.isEmpty {
                Text(note).font(UI.small).foregroundStyle(UI.label2).lineSpacing(1)
                    .lineLimit(ChoiceCard.noteLineLimit(for: .world, reviewingLooks: false))
                    .fixedSize(horizontal: false, vertical: true).help(note)
            }
        }
        .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 10)
        .background(shape.fill(selected ? UI.ai.opacity(0.085) : hovering ? UI.hover : UI.field))
        .overlay(shape.strokeBorder(selected ? UI.ai : UI.fieldBorder, lineWidth: selected ? 1.5 : 1))
        .animation(Motion.animation(UI.fade), value: hovering)
        .onChange(of: playing, initial: true) { _, playing in started = playing ? Date() : nil }
    }

    private var title: some View {
        HStack(spacing: 7) {
            if waiting || selected {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected || hovering ? UI.ai : UI.dim)
            }
            Text(option.id).font(UI.monoSmall.weight(.semibold)).foregroundStyle(UI.dim)
                .lineLimit(1).frame(maxWidth: 36).fixedSize()
            Text(option.title).font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 26).contentShape(Rectangle())
    }

    private func preview(_ sound: ChatChoice.Sound) -> some View {
        Button {
            sounds.toggleWorld(option, sound: sound, doc: doc, frames: frames)
        } label: {
            HStack(spacing: 5) {
                if active && sounds.preparing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(
                        systemName: active ? "stop.fill" : doc.monitorVolume == 0 ? "speaker.slash.fill" : "play.fill"
                    )
                    .font(.system(size: 10, weight: .medium))
                }
                Text(active ? "Stop" : "Preview").font(UI.small.weight(.medium))
            }
            .frame(width: 64)
        }
        .buttonStyle(HoverButtonStyle(name: "preview world", on: active, height: 26))
        .fixedSize()
        .accessibilityLabel((active ? "Stop preview of " : "Preview ") + option.title)
        .accessibilityValue(active ? (sounds.preparing ? "Preparing" : "Playing") : "Stopped")
        .help(
            active
                ? "Stop preview"
                : doc.monitorVolume == 0
                    ? "Preview frames with monitor volume muted"
                    : "Play the sound and follow the frames without choosing this world")
    }

    @ViewBuilder private func strip(_ visual: ChatChoice.Visual) -> some View {
        if let scene = frames.scene(doc, visual.scene) {
            let times = visual.times
            let animate = playing && !Motion.reduce && times.count > 1
            SwiftUI.TimelineView(.animation(minimumInterval: 1 / 24, paused: !animate)) { context in
                let state = ChoiceVisual.moodCrossfade(
                    elapsed: started.map { context.date.timeIntervalSince($0) } ?? 0, count: times.count)
                HStack(spacing: 4) {
                    ForEach(times.indices, id: \.self) { i in
                        let emphasis =
                            animate ? (i == state.current ? 1 - state.blend : i == state.next ? state.blend : 0) : 1
                        let frame = ChoiceVisual(
                            doc: doc, frames: frames, visual: visual, playing: false, times: [times[i]])
                        if frames.isFailed(scene, times[i], 320) {
                            frame
                        } else {
                            Button {
                                inspect(i)
                            } label: {
                                frame
                                    .opacity(0.55 + 0.45 * emphasis)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4).strokeBorder(
                                            UI.ai.opacity(playing ? emphasis : 0), lineWidth: 1.5)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).cursor(.pointingHand)
                            .accessibilityLabel("Enlarge \(option.title), frame \(i + 1)")
                            .help("View frame \(i + 1) large")
                        }
                    }
                }
                .frame(maxHeight: 140)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Label("Preview unavailable", systemImage: "film").font(UI.small).foregroundStyle(UI.dim)
        }
    }
}
