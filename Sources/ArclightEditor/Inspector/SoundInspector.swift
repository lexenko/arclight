import AppKit
import ArclightCore
import SwiftUI

struct SoundInspector: View {
    let doc: EditorDocument
    let id: String
    @Environment(\.notePresenter) private var notes
    @Environment(\.inspectorQuery) private var query

    private var clipKey: SoundClipKey? { doc.soundClipKey(forSelection: id) }
    private var isReference: Bool { id == EditorDocument.sceneAudioId }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isReference, let a = doc.scene.audio {
                inspectorBody(ref: a, key: .reference, soundIndex: nil)
            } else if let i = doc.scene.sounds?.firstIndex(where: { $0.id == id }) {
                inspectorBody(ref: doc.scene.sounds![i], key: .sound(id: id), soundIndex: i)
            }
        }
    }

    private static let listField = Schema.sceneFields.first { $0.name == "sounds" }
    private static let audioField = Schema.sceneFields.first { $0.name == "audio" }

    private func matches(_ keywords: String) -> Bool {
        query.isEmpty || keywords.lowercased().contains(query)
    }

    @ViewBuilder
    private func inspectorBody(ref: AudioRef, key: SoundClipKey, soundIndex: Int?) -> some View {
        let role = SoundStemRole.resolve(ref.role, isReference: isReference)
        let roleInferred = !SoundStemRole.isKnown(ref.role)
        let info = doc.soundClip(ref)
        let missing = info == nil
        let subtitle: String = {
            if missing { return "Missing media" }
            if !isReference && !doc.scene.includesSound(ref) { return "Excluded at this intensity" }
            return isReference ? "Scene audio · \(role.title)" : role.title
        }()

        InspectorHeader(
            icon: SoundStemStyle.symbol(for: role),
            title: isReference ? (ref.src as NSString).lastPathComponent : id,
            subtitle: subtitle,
            doc: "\((ref.src as NSString).lastPathComponent) at \(fmt(ref.offset ?? 0)) s."
        ) {
            actions
        }
        Hairline()

        if missing {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(UI.warning)
                Text("Audio file “\(ref.src)” not found in assets/.").font(UI.small).foregroundStyle(UI.label2)
            }
            .padding(UI.inset)
            Hairline()
        }

        // Stem role picker
        if matches("role stem score ambience foley voice") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SmallCapsLabel("Stem role")
                    Spacer()
                    if roleInferred {
                        Text("Role unassigned").font(UI.monoSmall).foregroundStyle(UI.warning)
                    }
                }
                AnimatedTabs(
                    options: SoundStemRole.ordered,
                    selection: Binding(
                        get: { role },
                        set: { doc.assignSoundRole(key, role: $0) }
                    ),
                    fill: true
                ) { $0.title }
            }
            .padding(UI.inset)
            Hairline()
        }

        // Quick frame nudge, solo, loop, follow
        if matches("follow nudge solo loop duplicate timing offset") {
            ClipControls(doc: doc, id: id, clip: ref)
            if isReference {
                Text("Scene reference audio plays on the scene clock and drives Voice ducking when its role is Voice.")
                    .font(.system(size: 10.5)).foregroundStyle(UI.faint)
                    .padding(.horizontal, UI.inset).padding(.bottom, 8)
            }
            Hairline()
        }

        if matches("repeat playback loop crossfade seam length duration end") {
            SoundRepeatControl(doc: doc, key: key, ref: ref, clip: info?.0)
                .id("repeat-\(doc.scene.id)-\(key.stableSortKey)")
            Hairline()
        }

        // Tactile Tone control (Warm <-> Bright curve)
        if matches("tone warm bright eq lowpass highpass filter") {
            SoundToneControl(doc: doc, key: key, ref: ref)
            Hairline()
        }

        // Distance / Space control (Dry / Room / Hall / Cathedral)
        if matches("space distance reverb dry room hall cathedral width tail") {
            SoundSpaceControl(doc: doc, key: key, ref: ref, clip: info?.0)
            Hairline()
        }

        if matches("shared room space send wet dry") {
            SoundRoomSendControl(doc: doc, key: key, ref: ref)
                .id("send-\(doc.scene.id)-\(key.stableSortKey)")
            Hairline()
        }

        // Stereo Pan control
        if matches("pan stereo left right center") {
            SoundPanControl(doc: doc, key: key, ref: ref)
            Hairline()
        }

        // Fades control
        if matches("fade fadein fadeout envelope") {
            SoundFadeControls(doc: doc, key: key, ref: ref, clip: info?.0)
            Hairline()
        }

        // Ducking helper note when reference voiceover is absent
        if !isReference, matches("duck voice sidechain"), doc.scene.audio == nil {
            HStack(spacing: 6) {
                Image(systemName: "waveform.circle").foregroundStyle(UI.dim)
                Text("Add scene voiceover to use ducking").font(UI.small).foregroundStyle(UI.dim)
            }
            .padding(.horizontal, UI.inset).padding(.vertical, 8)
            Hairline()
        }

        // Collapsible Advanced DSP preserving full schema searchability
        if isReference, let f = Self.audioField, case .object(let schema) = f.kind {
            CollapsibleSection(title: "Advanced DSP", forceOpen: !query.isEmpty) {
                ObjectSection(
                    doc: doc, slot: doc.slot(.scene, "audio", field: f), schema: schema, asSection: false, title: "")
            }
        } else if let idx = soundIndex, let list = Self.listField, case .list(let schema) = list.kind {
            let slot = doc.slot(.scene, "sounds", field: list)
            let fields = schema.fields.filter { $0.name != "id" }
            let filtered = query.isEmpty ? fields : fields.filter { $0.matches(query) }
            if !filtered.isEmpty || query.isEmpty {
                CollapsibleSection(title: "Advanced DSP", forceOpen: !query.isEmpty) {
                    FieldList(doc: doc, fields: filtered, showAdvanced: !query.isEmpty) { f in
                        doc.child(slot, ["\(idx)", f.name], f)
                    }
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if Pref.chatEnabled {
                IconButton(symbol: "text.bubble.fill", help: "Add a note to AI Chat") {
                    notes?.begin(doc.chat, doc.soundNoteReferences(id))
                }
            }
            IconButton(symbol: "trash", help: "Remove (⌫)") { doc.deleteSelection() }
            IconButton(symbol: "xmark", help: "Back to the scene") { doc.selectedSound = nil }
        }
    }
}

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
                Slider(
                    value: Binding(
                        get: { effectiveAmount },
                        set: { v in
                            let snapped = abs(v) < 0.04 ? 0 : v
                            draftAmount = snapped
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
                SmallCapsLabel("Distance / Space")
                Spacer()
                if state == .custom {
                    Text("Custom (\(ref.space ?? "reverb"))").font(UI.monoSmall).foregroundStyle(UI.accent)
                } else if let selected {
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
        .padding(UI.inset)
    }
}

struct SoundPanControl: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef

    @State private var draftPan: Double?
    @State private var editing = false

    private var pan: Double { draftPan ?? (ref.pan ?? 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SmallCapsLabel("Stereo Pan")
                Spacer()
                Text(panLabel(pan)).font(UI.monoSmall).foregroundStyle(abs(pan) > 0.01 ? UI.text : UI.dim)
                if abs(pan) > 0.01 {
                    Button("Center") {
                        draftPan = nil
                        doc.editSoundClip(key, grow: false) { $0.pan = nil }
                    }
                    .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.dim).cursor(.pointingHand)
                }
            }
            HStack(spacing: 8) {
                Text("L").font(UI.monoSmall).foregroundStyle(UI.dim)
                Slider(
                    value: Binding(
                        get: { pan },
                        set: { v in
                            let snapped = abs(v) < 0.04 ? 0 : (v * 100).rounded() / 100
                            draftPan = snapped
                        }
                    ),
                    in: -1...1,
                    onEditingChanged: { on in
                        if on {
                            editing = true
                            doc.beginGesture()
                        } else {
                            if let p = draftPan {
                                doc.editSoundClip(key, grow: false) { $0.pan = abs(p) < 1e-4 ? nil : p }
                            }
                            doc.endGesture()
                            draftPan = nil
                            editing = false
                        }
                    }
                )
                .accessibilityLabel("Stereo Pan")
                .accessibilityValue(panLabel(pan))
                Text("R").font(UI.monoSmall).foregroundStyle(UI.dim)
            }
        }
        .padding(UI.inset)
        .onDisappear {
            if editing { doc.endGesture(); editing = false; draftPan = nil }
        }
    }

    private func panLabel(_ v: Double) -> String {
        if abs(v) < 0.01 { return "Center" }
        return v < 0 ? "L \(Int((-v * 100).rounded()))%" : "R \(Int((v * 100).rounded()))%"
    }
}

struct SoundFadeControls: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let ref: AudioRef
    let clip: AudioClip?

    @State private var draftIn: Double?
    @State private var draftOut: Double?
    @State private var editing = false

    private var maxSpan: Double {
        max(0.05, clip.map { max(0.05, $0.audibleEnd - $0.audibleStart) } ?? doc.scene.duration)
    }

    var body: some View {
        let fadeIn = draftIn ?? (ref.fadeIn ?? 0)
        let fadeOut = draftOut ?? (ref.fadeOut ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            SmallCapsLabel("Fades")
            fadeRow(title: "Fade in", value: fadeIn, isIn: true)
            fadeRow(title: "Fade out", value: fadeOut, isIn: false)
        }
        .padding(UI.inset)
        .onDisappear {
            if editing { doc.endGesture(); editing = false; draftIn = nil; draftOut = nil }
        }
    }

    private func fadeRow(title: String, value: Double, isIn: Bool) -> some View {
        let frames = Int((value * doc.fps).rounded())
        let ms = Int((value * 1000).rounded())
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(UI.small).foregroundStyle(UI.label2)
                Spacer()
                Text(value < 1e-4 ? "0 ms" : "\(ms) ms · \(frames)f")
                    .font(UI.monoSmall).foregroundStyle(UI.dim)
            }
            Slider(
                value: Binding(
                    get: { min(maxSpan, value) },
                    set: { v in
                        let snapped = (v * doc.fps).rounded() / doc.fps
                        if isIn { draftIn = snapped } else { draftOut = snapped }
                    }
                ),
                in: 0...maxSpan,
                onEditingChanged: { on in
                    if on {
                        editing = true
                        doc.beginGesture()
                    } else {
                        let chosen = isIn ? draftIn : draftOut
                        if let c = chosen {
                            doc.editSoundClip(key, grow: false) { r in
                                if isIn { r.fadeIn = c < 1e-5 ? nil : c } else { r.fadeOut = c < 1e-5 ? nil : c }
                            }
                        }
                        doc.endGesture()
                        if isIn { draftIn = nil } else { draftOut = nil }
                        editing = false
                    }
                }
            )
            .accessibilityLabel(title)
        }
    }
}
