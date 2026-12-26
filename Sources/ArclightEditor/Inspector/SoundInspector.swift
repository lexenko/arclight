import AppKit
import ArclightCore
import SwiftUI

struct SoundInspector: View {
    let doc: EditorDocument
    let id: String
    @Environment(\.notePresenter) private var notes
    @Environment(\.inspectorQuery) private var query

    private var isReference: Bool { id == EditorDocument.sceneAudioId }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isReference, let a = doc.scene.audio {
                inspectorBody(ref: a, key: .reference, soundIndex: nil)
            } else if let i = doc.scene.sounds?.firstIndex(where: { $0.id == id }) {
                inspectorBody(ref: doc.scene.sounds![i], key: .sound(id: id), soundIndex: i)
            }
        }.id([doc.scene.id, id])
    }

    private static let listField = Schema.sceneFields.first { $0.name == "sounds" }
    private static let audioField = Schema.sceneFields.first { $0.name == "audio" }

    private func matches(_ keywords: String) -> Bool {
        query.isEmpty || keywords.lowercased().contains(query)
    }

    @ViewBuilder
    private func inspectorBody(ref: AudioRef, key: SoundClipKey, soundIndex: Int?) -> some View {
        let role = SoundStemRole.resolve(ref.role, isReference: isReference)
        let schema = (isReference ? Self.audioField : Self.listField)?.subSchema
        let fields = schema?.fields.filter { $0.name != "id" && $0.matches(query) } ?? []
        let info = doc.soundClip(ref)
        let file = (ref.src as NSString).lastPathComponent
        let studio = doc.soundStudio.active
        let excluded = !isReference && !doc.scene.includesSound(ref)
        if studio {
            studioHeader(ref, key: key, role: role, info: info)
            if !isReference, info != nil, let part = PhraseTimeline(ref: ref, duration: doc.scene.duration) {
                HStack {
                    Button {
                        if doc.soundStudio.performance?.key == key {
                            doc.closePerformance()
                        } else if let p = doc.soundStemLayout().placement(for: key) {
                            doc.openPerformance(p)
                        }
                    } label: {
                        Label(
                            doc.soundStudio.performance?.key == key ? "Back to tracks" : "Edit " + part.countLabel,
                            systemImage: "pianokeys")
                    }.buttonStyle(PillButtonStyle(compact: true))
                    Spacer()
                    instrumentMenu(key, part: part)
                }.padding(.horizontal, UI.inset).padding(.bottom, 10)
            }
        } else {
            InspectorHeader(
                icon: SoundStemStyle.symbol(for: role),
                title: isReference ? file : id,
                subtitle: isReference ? "Scene audio" : "",
                doc: "\(isReference ? "" : file + " · ")Starts at \(fmt(ref.offset ?? 0)) s"
            ) { actions }
        }

        if info == nil || excluded {
            Label(
                info == nil ? "Missing audio in assets/ — \(ref.src)" : "Excluded at this intensity",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(UI.small).foregroundStyle(UI.isDark ? UI.warning : UI.text)
            .padding(.horizontal, UI.inset).padding(.bottom, 6)
        }

        if matches("role stem score ambience foley voice solo mute preview loop")
            || fields.contains(where: { ["role", "mute"].contains($0.name) })
        {
            HStack(spacing: 6) {
                if studio {
                    StudioAuditionButton(doc: doc, id: id, ref: ref).disabled(info == nil)
                } else {
                    roleMenu(key, ref: ref, role: role)
                }
                Spacer(minLength: 0)
                Button(ref.mute == true ? "Muted" : "Mute") {
                    doc.editSoundClip(key) { $0.mute = $0.mute == true ? nil : true }
                }
                .buttonStyle(PillButtonStyle(primary: ref.mute == true, compact: true))
                .accessibilityLabel("Mute clip in playback and export")
                .accessibilityValue(ref.mute == true ? "On" : "Off")
                .help("Mute this clip in playback and export. Solo still previews it.")
                Button(doc.soloSound == id ? "Unsolo" : "Solo") { doc.toggleClipSolo(id) }
                    .buttonStyle(PillButtonStyle(primary: doc.soloSound == id, compact: true))
                    .accessibilityLabel("Solo clip during playback")
                    .accessibilityValue(doc.soloSound == id ? "On" : "Off")
                    .help("Listen to this clip alone until you change selection. Export stays unchanged.")
                    .disabled(info == nil && doc.soloSound != id)
                if !studio {
                    Button {
                        doc.loopSound(ref)
                    } label: {
                        Image(systemName: "repeat").frame(width: 18)
                    }
                    .accessibilityLabel("Preview loop")
                    .buttonStyle(PillButtonStyle(compact: true))
                    .disabled(info == nil)
                    .help("Loop this range during playback. Use Timing & repeat for exported loops.")
                }
            }
            .padding(.horizontal, UI.inset).padding(.bottom, 10)
        }
        Hairline()

        let parameters = ClipMixParameter.allCases.filter {
            matches($0.keywords) || fields.contains(where: $0.matchesField)
        }
        let span = info.map { $0.0.audibleEnd - $0.0.audibleStart } ?? doc.scene.duration
        mixRows(parameters, key: key, ref: ref, span: span)

        let timing = fields.filter { ["offset", "trim", "length"].contains($0.name) }
        if matches("follow nudge duplicate timing offset repeat playback loop crossfade seam length duration end")
            || !timing.isEmpty || fields.contains(where: { $0.name == "loop" })
        {
            ClipDisclosure(title: "Timing & repeat", detail: SoundRepeatMode(ref).rawValue) {
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Text("Nudge").font(UI.small).foregroundStyle(UI.label2)
                        Spacer(minLength: 2)
                        ForEach([-6, -1, 1, 6], id: \.self) { frames in
                            Button(String(format: "%+d", frames)) { doc.nudgeSound(frames) }
                                .accessibilityLabel("Move \(frames) frames")
                        }
                    }.buttonStyle(PillButtonStyle(compact: true))
                        .help("Move by frames · ⌥← / → one frame · ⇧⌥← / → six frames")
                    fieldList(timing.filter { $0.name != "length" || ref.loop != true }, index: soundIndex)
                    if !isReference {
                        SoundFollowLayerPicker(doc: doc, id: id, clip: ref)
                    } else {
                        Text("Scene audio drives ducking when its role is Voice.").font(UI.small).foregroundStyle(
                            UI.dim)
                    }
                }.padding(.horizontal, UI.inset)
                SoundRepeatControl(doc: doc, key: key, ref: ref, clip: info?.0)
            }
        }

        if matches(
            "tone warm bright eq lowpass highpass filter space distance reverb dry room hall cathedral width tail shared send wet"
        ) {
            ClipDisclosure(title: "Tone & space", detail: ref.space?.capitalized ?? "") {
                SoundSpaceControl(doc: doc, key: key, ref: ref, clip: info?.0)
                SoundToneControl(doc: doc, key: key, ref: ref)
                SoundRoomSendControl(doc: doc, key: key, ref: ref)
            }
        }

        let advanced = fields.filter {
            ClipMixParameter(rawValue: $0.name) == nil
                && !["mute", "role", "offset", "trim", "length", "loop"].contains($0.name)
        }
        if !advanced.isEmpty || matches("duck voice sidechain") {
            ClipDisclosure(title: "Source & advanced") {
                VStack(alignment: .leading, spacing: 8) {
                    if advanced.contains(where: { $0.name == "minimumIntensity" }) {
                        SmallCapsLabel("Play from intensity")
                        AnimatedTabs(
                            options: SoundIntensity.allCases,
                            selection: Binding(
                                get: { ref.minimumIntensity ?? .sparse },
                                set: { choice in
                                    doc.editSoundClip(key) { $0.minimumIntensity = choice == .sparse ? nil : choice }
                                }), fill: true
                        ) { $0.rawValue.capitalized }
                        .help("Choose the lowest intensity that plays this clip. Voice always plays unless muted.")
                    }
                    fieldList(advanced.filter { $0.name == "src" }, index: soundIndex)
                        .environment(\.inspectorIndent, UI.labelWidth - 48)
                    fieldList(advanced.filter { !["minimumIntensity", "src"].contains($0.name) }, index: soundIndex)
                    if !isReference, matches("duck voice sidechain"), doc.scene.audio == nil {
                        Text("Add scene voiceover to use ducking").font(UI.small).foregroundStyle(UI.dim)
                    }
                }.padding(.horizontal, UI.inset).padding(.bottom, 12)
            }
        }
    }

    @ViewBuilder private func mixRows(
        _ parameters: [ClipMixParameter], key: SoundClipKey, ref: AudioRef, span: Double
    ) -> some View {
        if !parameters.isEmpty {
            VStack(spacing: 6) {
                ForEach(parameters, id: \.self) { parameter in
                    SoundClipMixRow(doc: doc, key: key, ref: ref, parameter: parameter, span: span)
                }
            }.padding(.horizontal, UI.inset).padding(.vertical, 10)
            Hairline()
        }
    }

    private func instrumentMenu(_ key: SoundClipKey, part: PhraseTimeline) -> some View {
        let phrase = part.phrase
        let name = phrase.voice.map(StudioLibraryCatalog.voiceName) ?? phrase.sample ?? "Sound"
        return InstrumentPicker(name: name, phrase: phrase) { voice in
            guard let p = doc.soundStemLayout().placement(for: key), p.ref.phrase == phrase else {
                doc.flash("This part changed. Select it again.")
                return
            }
            doc.editEvent(.voice(voice), in: p)
        }
        .frame(maxWidth: 130, alignment: .trailing)
        .disabled(doc.soundStudio.printing != nil)
        .accessibilityLabel("Change instrument, \(name)")
        .help("Change the sound of this whole part. Notes, timing and clip effects stay in place. Undo with ⌘Z.")
    }

    private func roleMenu(_ key: SoundClipKey, ref: AudioRef, role: SoundStemRole) -> some View {
        let assigned = SoundStemRole.isKnown(ref.role)
        return ThemedMenu(title: assigned ? role.title : "\(role.title) · Auto") { dismiss in
            ForEach(SoundStemRole.ordered, id: \.self) { option in
                PopoverMenuRow(title: option.title, symbol: SoundStemStyle.symbol(for: option), checked: option == role)
                {
                    dismiss()
                    doc.assignSoundRole(key, role: option)
                }
            }
        }
        .accessibilityLabel("Stem role, \(role.title)")
        .help(assigned ? "Change stem role" : "Role unassigned. Choose a stem.")
    }

    private func studioHeader(
        _ ref: AudioRef, key: SoundClipKey, role: SoundStemRole, info: (AudioClip, AudioFileCache.Entry)?
    ) -> some View {
        let name = isReference ? (ref.src as NSString).lastPathComponent : id
        let tint = UI.stemTint(role)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: SoundStemStyle.symbol(for: role)).font(UI.small).foregroundStyle(tint)
                Text(name).font(UI.font.weight(.semibold)).foregroundStyle(UI.text).lineLimit(1)
                    .truncationMode(.middle).help("\(name)\n\(ref.src)")
                Spacer(minLength: 0)
                roleMenu(key, ref: ref, role: role).fixedSize()
                ThemedMenu(title: "Clip actions", symbol: "ellipsis", align: .trailing) { dismiss in
                    if let clip = info?.0, clip.audibleEnd > clip.audibleStart {
                        PopoverMenuRow(title: "Loop for playback", symbol: "repeat") {
                            dismiss()
                            doc.loopSound(ref)
                        }
                        PopoverMenuRow(title: "Select clip range", symbol: "selection.pin.in.out") {
                            dismiss()
                            doc.selectStudioRange(for: clip)
                        }
                    }
                    if Pref.chatEnabled {
                        PopoverMenuRow(title: "Add note to Chat", symbol: "text.bubble") {
                            dismiss()
                            notes?.begin(doc.chat, doc.soundNoteReferences(id))
                        }
                    }
                    if !isReference {
                        PopoverMenuRow(title: "Duplicate at playhead", symbol: "plus.square.on.square") {
                            dismiss()
                            doc.duplicateSound(id)
                        }
                    }
                    PopoverMenuDivider()
                    PopoverMenuRow(title: "Remove clip", symbol: "trash", trailing: "⌫", destructive: true) {
                        dismiss()
                        if doc.selectedSound == id { doc.deleteSelection() }
                    }
                }
                IconButton(symbol: "xmark", help: "Back to the mix") { doc.selectedSound = nil }
                    .accessibilityLabel("Back to the mix")
            }
            if let (clip, entry) = info, clip.audibleEnd > clip.audibleStart {
                StudioClipRangeButton(doc: doc, clip: clip, peaks: entry.peaks ?? [], tint: tint)
            }
        }.padding(.horizontal, UI.inset).padding(.vertical, 10)
    }

    @ViewBuilder private func fieldList(_ fields: [Field], index: Int?) -> some View {
        if let field = isReference ? Self.audioField : Self.listField {
            let slot = doc.slot(.scene, field.name, field: field)
            FieldList(doc: doc, fields: fields, showAdvanced: true) { f in
                if let index { return doc.child(slot, [String(index), f.name], f) }
                return doc.child(slot, f)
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
            if !isReference {
                IconButton(symbol: "plus.square.on.square", help: "Duplicate at the playhead") {
                    doc.duplicateSound(id)
                }
            }
            IconButton(symbol: "trash", help: "Remove (⌫)") { doc.deleteSelection() }
            IconButton(symbol: "xmark", help: "Back to the scene") { doc.selectedSound = nil }
        }
    }
}

private struct InstrumentPicker: View {
    let name: String
    let phrase: SoundPhrase
    let choose: (String) -> Void
    @State private var open = false
    @State private var group: SoundPhrase.VoiceFamily?

    private func voiceOrder(_ a: String, _ b: String) -> Bool {
        StudioLibraryCatalog.voiceName(a).localizedStandardCompare(StudioLibraryCatalog.voiceName(b))
            == .orderedAscending
    }

    var body: some View {
        FieldButton(
            spacing: 5, height: 24,
            action: {
                group = nil
                open.toggle()
            }
        ) {
            Text(name).font(UI.small).foregroundStyle(UI.text).lineLimit(1).truncationMode(.middle)
        }
        .fastPopover(isPresented: $open, align: .trailing) {
            VStack(alignment: .leading, spacing: 1) {
                if let group {
                    PopoverMenuRow(title: group.title, symbol: "chevron.left") { self.group = nil }
                    PopoverMenuDivider()
                    // Keep Back above the scroll view, including for the full Foley catalog.
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(group.names.sorted(by: voiceOrder), id: \.self) { voice in
                                    let supported = phrase.supportsVoice(voice)
                                    PopoverMenuRow(
                                        title: StudioLibraryCatalog.voiceName(voice), checked: phrase.voice == voice,
                                        disabled: !supported
                                    ) {
                                        open = false
                                        if voice != phrase.voice { choose(voice) }
                                    }
                                    .help(supported ? voice : "\(voice) is outside this part’s pitch range")
                                    .id(voice)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(13, CGFloat(group.names.count)) * 26)
                        .onAppear {
                            if let voice = phrase.voice, group.names.contains(voice) {
                                reader.scrollTo(voice, anchor: .center)
                            }
                        }
                    }
                } else {
                    ForEach(phrase.voiceFamilies, id: \.title) { family in
                        PopoverMenuRow(
                            title: family.title, checked: phrase.voice.map(family.names.contains) == true,
                            hasSubmenu: true
                        ) { group = family }
                    }
                }
            }.padding(6).frame(width: 238)
        }
    }
}

private struct StudioClipRangeButton: View {
    let doc: EditorDocument
    let clip: AudioClip
    let peaks: [Float]
    let tint: Color
    @State private var hover = false

    var body: some View {
        let range = SoundTimelineRange.enclosing(clip, fps: doc.fps, duration: doc.scene.duration)
        let marked = doc.soundStudio.range == range
        Button {
            if marked { doc.clearSoundRange() } else { doc.selectStudioRange(for: clip) }
        } label: {
            HStack(spacing: 8) {
                Text(TransportBar.timecode(clip.audibleStart))
                StudioClipWaveform(clip: clip, peaks: peaks, tint: tint)
                    .frame(height: 19)
                    .overlay { StudioWaveformCursor(clock: doc.clock, clip: clip) }
                Text(TransportBar.timecode(clip.audibleEnd))
            }
            .font(UI.monoSmall).foregroundStyle(marked ? UI.focus : UI.label2)
            .frame(height: 25).padding(.horizontal, 4)
            .background(
                marked ? UI.focus.opacity(0.12) : hover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .accessibilityLabel(marked ? "Clear clip range" : "Select clip range")
        .accessibilityValue("From \(fmt(clip.audibleStart)) to \(fmt(clip.audibleEnd)) seconds")
        .accessibilityAddTraits(marked ? .isSelected : [])
        .help(marked ? "Clear passage selection" : "Select this clip’s full time range without moving the playhead")
    }
}

/// Reposition only the cursor during playback, leaving the waveform and inspector stable.
private struct StudioWaveformCursor: View {
    let clock: PlayClock
    let clip: AudioClip

    var body: some View {
        let time = clock.time
        if time >= clip.audibleStart && time < clip.audibleEnd {
            let progress = (time - clip.audibleStart) / (clip.audibleEnd - clip.audibleStart)
            GeometryReader { proxy in
                Capsule().fill(UI.text).frame(width: 1.5, height: proxy.size.height)
                    .background { Capsule().fill(UI.panel).frame(width: 3.5) }
                    .position(x: progress * proxy.size.width, y: proxy.size.height / 2)
            }.allowsHitTesting(false).accessibilityHidden(true)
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

struct ClipDisclosure<Content: View>: View {
    let title: String
    var detail: String = ""
    @ViewBuilder let content: () -> Content
    @Environment(\.inspectorQuery) private var query
    @State private var expanded = false

    var body: some View {
        SectionTitle(
            title: title, collapsible: query.isEmpty, open: expanded || !query.isEmpty,
            trailing: detail.isEmpty ? nil : AnyView(Text(detail).font(UI.monoSmall).foregroundStyle(UI.dim))
        ) {
            expanded.toggle()
        }
        if expanded || !query.isEmpty { content() }
        Hairline()
    }
}
