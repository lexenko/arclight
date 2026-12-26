import ArclightCore
import SwiftUI

struct SoundStemFader: View {
    let doc: EditorDocument
    let role: SoundStemRole
    let count: Int
    @State private var draft: Double?

    private var mix: SoundStemMix { doc.stemMix(role) }
    private var tint: Color { SoundStemStyle.tint(for: role) }
    private var soloed: Bool { doc.soundStudio.soloStem == role }

    var body: some View {
        let db = draft ?? SoundStemStyle.dB(fromLinear: mix.effectiveGain)
        let label = db <= -59.5 ? "−∞" : abs(db) < 0.05 ? "0.0" : String(format: "%+.1f", db)
        let empty = count == 0 && mix.isNeutral && !soloed
        HStack(spacing: 4) {
            Image(systemName: SoundStemStyle.symbol(for: role))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(role.title).font(UI.small.weight(.medium)).foregroundStyle(empty ? UI.dim : UI.text)
                if !empty {
                    Text(mix.isMuted ? "Muted" : soloed ? "Solo" : count == 1 ? "1 clip" : "\(count) clips")
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(mix.isMuted && UI.isDark ? UI.warning : soloed ? UI.focus : UI.dim)
                }
            }.frame(width: 63, alignment: .leading).lineLimit(1)
            if empty {
                Spacer()
                Button {
                    doc.importSound(role: role)
                } label: {
                    Label("Import", systemImage: "plus").font(UI.small).foregroundStyle(UI.label2)
                        .padding(.horizontal, 5).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .accessibilityLabel("Import \(role.title.lowercased()) audio")
                    .help("Add a file to \(role.title) at the playhead")
            } else {
                ThemedSlider(
                    value: Binding(
                        get: { db },
                        set: { value in
                            let snapped = (value * 2).rounded() / 2
                            if draft != nil { draft = snapped } else { setLevel(snapped) }
                        }
                    ), in: -60...12, step: 0.5, tint: tint,
                    onEditingChanged: { dragging in
                        if dragging { draft = db } else if let v = draft { draft = nil; setLevel(v) }
                    }
                )
                .accessibilityLabel("\(role.title) level")
                .accessibilityValue("\(label) decibels")
                .accessibilityAdjustableAction { direction in
                    setLevel(min(12, max(-60, db + (direction == .increment ? 1 : -1))))
                }
                .help("Adjust \(role.title) in playback and export")
                Button {
                    doc.setStemGain(role, gain: nil)
                } label: {
                    Text(label).font(UI.monoSmall).foregroundStyle(UI.label2)
                        .frame(width: 38, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("\(label) dB · click to reset to 0 dB")
                    .accessibilityLabel("Reset \(role.title) level to zero decibels")
                StudioStemButton(doc: doc, role: role, control: .mute)
                StudioStemButton(doc: doc, role: role, control: .solo)
            }
        }.padding(.horizontal, 5).frame(height: empty ? 31 : 39)
            .background(RoundedRectangle(cornerRadius: 6).fill(soloed ? tint.opacity(0.12) : empty ? .clear : UI.field))
            .onChange(of: doc.scene.id) { _, _ in draft = nil }
    }

    private func setLevel(_ db: Double) {
        let gain = SoundStemStyle.linear(fromDB: db)
        if abs(gain - mix.effectiveGain) > 0.0005 { doc.setStemGain(role, gain: gain) }
    }
}

/// Keep mute (saved with the scene) and exclusive solo (monitor only) identical on both surfaces.
struct StudioStemButton: View {
    enum Control { case mute, solo }
    let doc: EditorDocument
    let role: SoundStemRole
    let control: Control
    @State private var hover = false

    var body: some View {
        let mute = control == .mute
        let on = mute ? doc.stemMix(role).isMuted : doc.soundStudio.soloStem == role
        let color = mute ? UI.warning : UI.stemTint(role)
        let shape = RoundedRectangle(cornerRadius: 5)
        Button {
            if mute { doc.toggleStemMute(role) } else { doc.toggleStemSolo(role) }
        } label: {
            Group {
                if on {
                    Image(systemName: mute ? "speaker.slash.fill" : "headphones").font(UI.small.weight(.semibold))
                } else {
                    Text(mute ? "M" : "S").font(UI.monoSmall.weight(.semibold))
                }
            }
            .foregroundStyle(on && UI.isDark ? color : on || hover ? UI.text : UI.label2)
            .frame(width: 26, height: 26)
            .background(on ? color.opacity(0.17) : hover ? UI.hover : UI.raised, in: shape)
            .overlay(shape.strokeBorder(on ? color.opacity(0.6) : hover ? UI.dim : UI.fieldBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .accessibilityLabel("\(role.title) \(mute ? "mute" : "solo")")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? .isSelected : [])
        .help(
            mute
                ? "\(on ? "Unmute" : "Mute") \(role.title) in playback and export. Individual clip mutes stay unchanged."
                : on
                    ? "Clear \(role.title) solo" : "Only monitor \(role.title) during playback. Export stays unchanged."
        )
    }
}
