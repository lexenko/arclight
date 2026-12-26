import ArclightCore
import SwiftUI

enum SoundRepeatMode: String, CaseIterable {
    case once = "Once"
    case toEnd = "To end"
    case timed = "For time"

    init(_ ref: AudioRef) {
        self = ref.loop == true ? (ref.length == nil ? .toEnd : .timed) : .once
    }

    func apply(to ref: inout AudioRef, duration: Double) {
        switch self {
        case .once:
            // Keep a deliberate end trim when stopping repetition.
            ref.loop = nil
        case .toEnd:
            ref.loop = true
            ref.length = nil
        case .timed:
            ref.loop = true
            if (ref.length ?? 0) <= 0 {
                ref.length = max(0.01, duration - (ref.offset ?? 0))
            }
        }
    }
}

struct SoundRepeatControl: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef
    let clip: AudioClip?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SmallCapsLabel("Repeat in scene")
            AnimatedTabs(
                options: SoundRepeatMode.allCases,
                selection: Binding(
                    get: { SoundRepeatMode(ref) },
                    set: { mode in
                        doc.editSoundClip(key) { mode.apply(to: &$0, duration: doc.scene.duration) }
                    }
                ), fill: true
            ) { $0.rawValue }
            if ref.loop == true {
                if let length = ref.length {
                    MetaField(label: "Play for", value: length, unit: "s") { seconds in
                        guard let seconds, seconds.isFinite, seconds > 0 else {
                            doc.flash("Enter a duration greater than zero")
                            return
                        }
                        doc.editSoundClip(key) { $0.length = seconds }
                    }
                    if length + (ref.offset ?? 0) > doc.scene.duration {
                        Text("Playback stops at the scene end.").font(UI.small).foregroundStyle(UI.dim)
                    }
                }
                let limit = clip.map { min(5, max(0, ($0.fileDuration - $0.trim) / 2)) } ?? 5
                if limit > 0 {
                    let fade = min(limit, ref.loopFade ?? AudioClip.defaultLoopFade)
                    SoundAmountSlider(
                        title: "Loop crossfade", value: fade, maximum: limit, unit: .milliseconds,
                        resettable: ref.loopFade != nil
                    ) { seconds in
                        doc.editSoundClip(key) { $0.loopFade = seconds }
                    }
                    .help("Blend the end into the start to smooth the join. Set zero for a precise beat.")
                } else {
                    Text("Trim starts past the audio.").font(UI.small).foregroundStyle(UI.warning)
                }
            }
        }
        .padding(UI.inset)
    }
}

struct SoundRoomSendControl: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SmallCapsLabel("Shared room")
            if let room = doc.scene.room {
                let amount = RoomBus.effectiveSend(for: ref, isReference: key == .reference)
                SoundAmountSlider(
                    title: "Send to \(room.preset.rawValue)", value: amount, maximum: 1, unit: .percent,
                    resettable: ref.send != nil
                ) { value in
                    doc.editSoundClip(key) { $0.send = value }
                }
                .help("Higher sends add more of the scene’s reflections to this clip. Zero keeps it out of the room.")
                if room.effectiveMix == 0 {
                    Text("Raise the room amount in the mix console to hear it.").font(UI.small).foregroundStyle(UI.dim)
                }
            } else {
                Button("Enable room for all clips") {
                    doc.setSharedRoom(.room)
                }
                .buttonStyle(PillButtonStyle(compact: true))
                .help("Add shared reflections to the scene. Change the room in the mix console.")
            }
        }
        .padding(UI.inset)
    }
}

/// Preview the value while dragging and rebuild the monitor mix once on release.
/// A keyboard or accessibility change outside a drag commits immediately.
private struct SoundAmountSlider: View {
    let title: String
    let value: Double
    let maximum: Double
    enum Unit { case milliseconds, percent }
    let unit: Unit
    let resettable: Bool
    let commit: (Double?) -> Void
    @State private var dragging = false
    @State private var draft: Double?

    var body: some View {
        let amount = min(maximum, draft ?? value)
        let label = unit == .percent ? "\(Int((amount * 100).rounded()))%" : "\(Int((amount * 1000).rounded())) ms"
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(UI.small).foregroundStyle(UI.label2)
                Spacer(minLength: 4)
                Text(label).font(UI.monoSmall).foregroundStyle(UI.dim)
                if resettable {
                    Button("Reset") { commit(nil) }
                        .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.dim).cursor(.pointingHand)
                }
            }
            ThemedSlider(
                value: Binding(
                    get: { amount },
                    set: { v in
                        if dragging { draft = v } else { commit(v) }
                    }
                ),
                in: 0...maximum, step: min(maximum, unit == .percent ? 0.01 : 0.001),
                onEditingChanged: { active in
                    dragging = active
                    if !active, let draft {
                        commit(draft)
                        self.draft = nil
                    }
                }
            )
            .accessibilityLabel(title)
            .accessibilityValue(label)
        }
    }
}
