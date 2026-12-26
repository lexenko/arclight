import AppKit
import ArclightCore
import SwiftUI

struct SoundToneControl: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef

    @State private var draftAmount: Double?
    @State private var editing = false

    private var toneState: SoundClipMacros.ToneState { SoundClipMacros.recognizeTone(ref) }

    private var effectiveAmount: Double {
        if let draftAmount { return draftAmount }
        if case .macro(let v) = toneState { return v }
        return 0
    }

    private var previewRef: AudioRef {
        guard let draftAmount else { return ref }
        var copy = ref
        SoundClipMacros.applyTone(draftAmount, to: &copy)
        return copy
    }

    var body: some View {
        let isCustom = (draftAmount == nil) && (toneState == .custom)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SmallCapsLabel("Tone")
                Spacer()
                if isCustom {
                    Text("Custom").font(UI.monoSmall).foregroundStyle(UI.accent)
                } else {
                    Text(toneLabel(effectiveAmount)).font(UI.monoSmall).foregroundStyle(UI.dim)
                }
                if isCustom || abs(effectiveAmount) > 0.01 {
                    Button("Reset") {
                        draftAmount = nil
                        doc.editSoundClip(key, grow: false) { SoundClipMacros.applyTone(0, to: &$0) }
                    }
                    .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.dim).cursor(.pointingHand)
                }
            }

            // Approximate log-frequency response curve (20 Hz…20 kHz)
            Canvas { ctx, size in
                let midY = size.height * 0.5
                ctx.fill(
                    Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6),
                    with: .color(UI.field))
                // 0 dB center rule
                ctx.stroke(
                    Path { p in
                        p.move(to: CGPoint(x: 4, y: midY))
                        p.addLine(to: CGPoint(x: size.width - 4, y: midY))
                    },
                    with: .color(UI.border), lineWidth: 1)

                let samples = 48
                var curve = Path()
                let refToDraw = previewRef
                for i in 0...samples {
                    let frac = Double(i) / Double(samples)
                    let hz = 20.0 * pow(1000.0, frac)  // 20 Hz to 20,000 Hz log scale
                    let db = SoundClipMacros.approximateResponseDB(for: refToDraw, at: hz)
                    let x = 4 + CGFloat(frac) * (size.width - 8)
                    let y = midY - CGFloat(db / 18.0) * (size.height * 0.42)
                    let pt = CGPoint(x: x, y: min(max(3, y), size.height - 3))
                    if i == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
                }
                ctx.stroke(curve, with: .color(isCustom ? UI.accent : UI.text), lineWidth: 1.75)
            }
            .frame(height: 44)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.border, lineWidth: 1))

            HStack(spacing: 8) {
                Text("Warm").font(UI.small).foregroundStyle(UI.dim)
                ThemedSlider(
                    value: Binding(
                        get: { effectiveAmount },
                        set: { v in
                            if editing {
                                draftAmount = abs(v) < 0.04 ? 0 : v
                            } else {
                                doc.editSoundClip(key) { SoundClipMacros.applyTone(v, to: &$0) }
                            }
                        }
                    ),
                    in: -1...1,
                    onEditingChanged: { on in
                        if on {
                            editing = true
                            doc.beginGesture()
                        } else {
                            if let amt = draftAmount {
                                doc.editSoundClip(key, grow: false) { SoundClipMacros.applyTone(amt, to: &$0) }
                            }
                            doc.endGesture()
                            draftAmount = nil
                            editing = false
                        }
                    }
                )
                .accessibilityLabel("Tone Warm to Bright")
                Text("Bright").font(UI.small).foregroundStyle(UI.dim)
            }
        }
        .padding(UI.inset)
        .onDisappear {
            if editing { doc.endGesture(); editing = false; draftAmount = nil }
        }
    }

    private func toneLabel(_ v: Double) -> String {
        if abs(v) < 0.02 { return "Neutral" }
        return v < 0 ? "Warm \(Int((-v * 100).rounded()))%" : "Bright \(Int((v * 100).rounded()))%"
    }
}

struct SoundSpaceControl: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef
    let clip: AudioClip?

    var body: some View {
        let state = SoundClipMacros.recognizeSpace(ref)
        let selected: SoundClipMacros.SpacePreset? = {
            if case .preset(let p) = state { return p }
            return nil
        }()
        let fx = ClipFX(ref)
        let tailClipped: Bool = {
            guard let fx, fx.tail > 0, let clip else { return false }
            return clip.end > doc.scene.duration + 0.05
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SmallCapsLabel(doc.soundStudio.active ? "Clip space" : "Distance / Space")
                Spacer()
                if state == .custom {
                    Text("Custom (\(ref.space ?? "reverb"))").font(UI.monoSmall).foregroundStyle(UI.accent)
                } else if let selected, !doc.soundStudio.active {
                    Text(selected.title).font(UI.monoSmall).foregroundStyle(UI.dim)
                }
            }
            AnimatedTabs(
                options: SoundClipMacros.SpacePreset.allCases.map { Optional($0) },
                selection: Binding(
                    get: { selected },
                    set: { preset in
                        guard let preset else { return }
                        doc.editSoundClip(key, grow: false) { SoundClipMacros.applySpace(preset, to: &$0) }
                    }
                ),
                fill: true
            ) { preset in
                preset?.title ?? "Custom"
            }
            if tailClipped, let fx {
                Text("Reverb tail (~\(fmt(fx.tail))s) extends past scene end.")
                    .font(.system(size: 10.5)).foregroundStyle(UI.warning)
            }
        }
        .padding(.horizontal, UI.inset).padding(.vertical, doc.soundStudio.active ? 10 : UI.inset)
    }
}
