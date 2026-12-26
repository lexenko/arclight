import ArclightCore
import SwiftUI

enum StudioInspectorTab: String {
    case mix = "Mix"
    case clip = "Clip"
    case direction = "Sound direction"
}

struct SoundMixConsole: View {
    let doc: EditorDocument
    @Preference(Pref.leftVisible) private var browserVisible = true
    @Preference(Pref.timelineVisible) private var timelineVisible = true

    var body: some View {
        @Bindable var studio = doc.soundStudio
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if studio.inspectorTab == .direction {
                    Button {
                        studio.inspectorTab = doc.selectedSound == nil ? .mix : .clip
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }.buttonStyle(.plain).font(UI.small).foregroundStyle(UI.label2).cursor(.pointingHand)
                } else if doc.selectedSound != nil {
                    AnimatedTabs(options: [.mix, .clip], selection: $studio.inspectorTab, fill: true) { $0.rawValue }
                } else {
                    Text("Mix").font(.system(size: 14, weight: .semibold)).foregroundStyle(UI.text)
                        .padding(.leading, 6)
                }
                Spacer(minLength: 0)
                if studio.inspectorTab != .direction {
                    ThemedMenu(title: "Mix options", symbol: "ellipsis", align: .trailing) { dismiss in
                        PopoverMenuRow(
                            title: "Sound direction…", symbol: "waveform",
                            trailing: doc.project.audioDirection == nil ? nil : "Active"
                        ) {
                            dismiss()
                            studio.inspectorTab = .direction
                        }
                        if !studio.comparison.hasBaseline {
                            PopoverMenuRow(title: "Save mix for A/B", symbol: "rectangle.split.2x1") {
                                dismiss()
                                doc.captureSoundBaseline()
                            }
                        }
                        if doc.scene.stemMix != nil {
                            PopoverMenuDivider()
                            PopoverMenuRow(title: "Reset levels and mutes", symbol: "arrow.counterclockwise") {
                                dismiss()
                                doc.edit(grow: false) { $0.stemMix = nil }
                                doc.flash("Mix reset · ⌘Z to undo")
                            }
                        }
                    }.help("Mix options and sound direction")
                }
            }
            .padding(.horizontal, 8).frame(height: 44)
            Hairline()
            // The transport already shows A/B. Keep a reminder when editing a
            // different mix from the one selected, or when the transport is hidden.
            if studio.comparison.active,
                studio.comparison.side == .a || studio.comparison.candidateScene != nil || !timelineVisible
            {
                let saved = studio.comparison.side == .a
                let preview = studio.comparison.candidateScene != nil
                HStack(spacing: 6) {
                    Label(
                        preview
                            ? "\(doc.studioComparisonTitle) selected · editing live mix"
                            : (saved ? "A selected · editing B" : "B selected · current mix"),
                        systemImage: "headphones"
                    )
                    .font(UI.small).foregroundStyle(UI.label2).lineLimit(1)
                    Spacer(minLength: 0)
                    if !preview {
                        Button(saved ? "Hear B" : "Hear A") { doc.setSoundCompareSide(saved ? .b : .a) }
                            .buttonStyle(PillButtonStyle(compact: true))
                    }
                }
                .padding(.horizontal, UI.inset).frame(height: 36).background(UI.raised)
                .animation(Motion.tabs, value: saved)
            }
            TabPage(selection: studio.inspectorTab) {
                ScrollView {
                    switch studio.inspectorTab {
                    case .mix: mixer
                    case .clip:
                        if let id = doc.selectedSound {
                            SoundInspector(doc: doc, id: id)
                        } else {
                            mixer
                        }
                    case .direction:
                        SoundDirectionEditor(doc: doc, inline: true) {
                            studio.inspectorTab = doc.selectedSound == nil ? .mix : .clip
                        }
                    }
                }
            }
        }.background(UI.panel)
    }

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 0) {
            let roles = doc.mixRoles
            if roles.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        "Choose a sound in the library or import a recording. You can adjust levels here once you add it."
                    )
                    .font(UI.font).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                    if !browserVisible || doc.soundStudio.browserTab == .project {
                        Button("Import audio…") { doc.importSound() }.buttonStyle(PillButtonStyle(primary: true))
                    }
                    if Pref.chatEnabled {
                        Button {
                            NotificationCenter.default.post(name: .showSoundStudioChat, object: doc)
                        } label: {
                            Label("Describe a soundtrack in Chat", systemImage: "bubble.left")
                                .frame(minHeight: 26).contentShape(Rectangle())
                        }.buttonStyle(.plain).cursor(.pointingHand).font(UI.small).foregroundStyle(UI.focus)
                    }
                }.padding(UI.inset)
            } else {
                VStack(spacing: 6) {
                    ForEach(roles) { role in
                        SoundStemFader(doc: doc, role: role, count: doc.soundCount(for: role))
                    }
                    if doc.soloSound != nil || doc.soundStudio.soloStem != nil {
                        HStack {
                            Text("Listening in solo").font(UI.small).foregroundStyle(UI.label2)
                            Spacer()
                            Button("Clear solo") { doc.clearAnySolo() }
                                .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.focus).cursor(.pointingHand)
                        }.padding(.horizontal, 4)
                    }
                }.padding(10)
                Hairline()
                SoundOutputMeter(
                    meter: doc.soundStudio.meter,
                    preparingMix: doc.preparingAudio || doc.soundStudio.comparison.preparing)
            }
            Hairline()
            if doc.scene.soundIntensity != nil
                || (doc.scene.sounds ?? []).contains(where: { ($0.minimumIntensity ?? .sparse) != .sparse })
            {
                SoundIntensityPicker(doc: doc)
                Hairline()
            }
            ClipDisclosure(title: "Shared room", detail: doc.scene.room?.preset.rawValue.capitalized ?? "Off") {
                SharedRoomControls(doc: doc)
            }
        }
    }
}

extension EditorDocument {
    func soundCount(for role: SoundStemRole) -> Int {
        let reference = scene.audio.map { SoundStemRole.resolve($0.role, isReference: true) == role ? 1 : 0 } ?? 0
        return (scene.sounds ?? []).reduce(reference) {
            $0 + (SoundStemRole.resolve($1.role, isReference: false) == role ? 1 : 0)
        }
    }

    /// A mute, a gain adjustment or monitoring can affect the next sound added to an empty group.
    var mixRoles: [SoundStemRole] {
        SoundStemRole.ordered.filter {
            soundStudio.showEmptyStems || soundCount(for: $0) > 0 || !stemMix($0).isNeutral
                || soundStudio.soloStem == $0
        }
    }
}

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

struct SoundIntensityPicker: View {
    let doc: EditorDocument

    private var hasTaggedSupport: Bool {
        (doc.scene.sounds ?? []).contains { $0.minimumIntensity == .balanced || $0.minimumIntensity == .full }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SmallCapsLabel("Scene intensity")
                Spacer()
                Text((doc.scene.soundIntensity ?? .full).rawValue.capitalized)
                    .font(UI.monoSmall).foregroundStyle(UI.dim)
            }
            AnimatedTabs(
                options: SoundIntensity.allCases,
                selection: Binding(
                    get: { doc.scene.soundIntensity ?? .full },
                    set: { doc.setSoundIntensity($0) }
                ),
                fill: true
            ) { level in
                level.rawValue.capitalized
            }
            if !hasTaggedSupport {
                Text("All clips play at every intensity")
                    .font(.system(size: 11)).foregroundStyle(UI.dim)
            }
        }
        .padding(UI.inset)
    }
}

struct SoundOutputMeter: View {
    let meter: SoundStudioMeter
    let preparingMix: Bool

    private func norm(_ db: Double) -> CGFloat {
        CGFloat(max(0, min(1, (db + 60.0) / 60.0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Output").font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                Text("dBFS").font(UI.label).foregroundStyle(UI.dim)
                Spacer()
                Text(preparingMix ? "Preparing audio" : meter.status.label)
                    .font(UI.small)
                    .foregroundStyle((meter.status == .muted || meter.clipped) && UI.isDark ? UI.warning : UI.dim)
                if meter.clipped {
                    Button {
                        meter.clearClip()
                    } label: {
                        Text("CLIP").font(UI.label).foregroundStyle(UI.text)
                            .padding(.horizontal, 5).frame(height: 22)
                            .background(UI.danger.opacity(0.27), in: RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityLabel("Clear peak warning")
                        .help("Peak reached 0 dBFS · click to reset")
                }
            }.lineLimit(1).frame(height: 22)
            channelBar(label: "L", level: meter.leftDB, peak: meter.peakHoldLeftDB)
            channelBar(label: "R", level: meter.rightDB, peak: meter.peakHoldRightDB)
            GeometryReader { proxy in
                ForEach([-60, -48, -36, -24, -12, 0], id: \.self) { tick in
                    Text(tick == 0 ? "0" : "−\(-tick)").font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(UI.dim)
                        .position(x: norm(Double(tick)) * proxy.size.width, y: 6)
                }
            }.frame(height: 12).padding(.leading, 16).padding(.trailing, 32)
                .accessibilityHidden(true)
        }.padding(.horizontal, UI.inset).padding(.top, 4).padding(.bottom, 8)
    }

    private func channelBar(label: String, level: Double, peak: Double) -> some View {
        HStack(spacing: 6) {
            Text(label).font(UI.monoSmall.weight(.medium)).foregroundStyle(UI.label2)
                .frame(width: 10, alignment: .leading)
            GeometryReader { g in
                let w = max(1, g.size.width)
                let fillW = w * norm(level)
                let holdX = w * norm(peak)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(UI.fieldBorder)
                    // Keep the warning and overload colors fixed at the loud end of the scale.
                    LinearGradient(
                        stops: [
                            .init(color: UI.success, location: 0.75), .init(color: UI.warning, location: 0.90),
                            .init(color: UI.danger, location: 0.99),
                        ], startPoint: .leading, endPoint: .trailing
                    )
                    .mask(alignment: .leading) { Rectangle().frame(width: fillW) }
                    ForEach(1...4, id: \.self) { tick in
                        Rectangle().fill(UI.panel.opacity(0.8)).frame(width: 1)
                            .offset(x: w * CGFloat(tick) / 5)
                    }
                    if peak > -58 {
                        Rectangle()
                            .fill(peak >= -0.5 ? UI.danger : UI.text)
                            .frame(width: 2)
                            .offset(x: max(0, min(w - 2, holdX - 1)))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 2))
            }
            .frame(height: 8)
            Text(level <= -59 ? "−∞" : String(format: "%.0f", level))
                .font(UI.monoSmall).foregroundStyle(UI.label2)
                .monospacedDigit().frame(width: 26, alignment: .trailing)
        }.frame(height: 11)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label == "L" ? "Left channel" : "Right channel")
            .accessibilityValue(level <= -59 ? "Silent" : "\(Int(level.rounded())) decibels")
    }
}

struct SoundCompareControls: View {
    let doc: EditorDocument
    let comparison: SoundComparisonState
    let close: () -> Void
    @State private var overwrite = false

    var body: some View {
        let changes = doc.soundChangeSummary
        let disabled = doc.soundRestoreDisabledReason
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Compare sound").font(UI.font.weight(.semibold))
                Spacer()
                Button("End comparison") {
                    close()
                    doc.endSoundComparison()
                }.buttonStyle(.plain).font(UI.small).foregroundStyle(UI.label2).cursor(.pointingHand)
                    .help("Discard A and keep the current scene")
            }
            if let range = comparison.window, comparison.active {
                Text("\(TransportBar.timecode(range.lowerBound)) – \(TransportBar.timecode(range.upperBound))")
                    .font(UI.mono).foregroundStyle(UI.label2)
            }
            if let error = comparison.error {
                Text(error).font(UI.small).foregroundStyle(UI.warning)
            } else if let match = comparison.match, !comparison.originalLevels {
                Text(match.status.label).font(UI.small).foregroundStyle(match.status.isMatched ? UI.label2 : UI.warning)
            }
            if comparison.isWindowPreview {
                Text("Window preview. Whole-scene loudness applies on export.").font(UI.small).foregroundStyle(UI.dim)
            }
            ThemedCheckbox(
                "Play at original levels",
                isOn: Binding(
                    get: { comparison.originalLevels }, set: { comparison.originalLevels = $0 })
            )
            .font(UI.small)
            .help("Turn off loudness matching for this comparison. Export stays unchanged.")
            Hairline()
            Text(changes.isEmpty ? "No changes since A" : changes)
                .font(UI.font.weight(.medium)).foregroundStyle(UI.text)
            Text(
                "A holds the scene’s sound until you leave Sound or switch scenes. Restore replaces the full mix and keeps picture edits."
            )
            .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            if overwrite {
                Text("Replace A with the current mix?").font(UI.small)
                HStack {
                    Button("Cancel") { overwrite = false }
                    Spacer()
                    Button("Replace A") {
                        doc.captureSoundBaseline(); close()
                    }
                    .buttonStyle(PillButtonStyle(primary: true, compact: true))
                }
            } else {
                HStack {
                    Button("Update A") { overwrite = true }.disabled(changes.isEmpty)
                    Spacer()
                    Button("Restore sound from A") {
                        if doc.restoreSoundBaseline() { close(); doc.flash("Sound restored · ⌘Z to undo") }
                    }.buttonStyle(PillButtonStyle(primary: true, compact: true))
                        .disabled(disabled != nil)
                }
                if let disabled, !changes.isEmpty {
                    Text(disabled).font(UI.small).foregroundStyle(UI.warning).fixedSize(
                        horizontal: false, vertical: true)
                }
            }
        }.buttonStyle(PillButtonStyle(compact: true))
            .foregroundStyle(UI.text).padding(UI.inset)
    }
}
