import ArclightCore
import SwiftUI

enum StudioInspectorTab: String, CaseIterable {
    case mix = "Mix"
    case clip = "Clip"
    case direction = "AI direction"
}

struct SoundMixConsole: View {
    let doc: EditorDocument

    var body: some View {
        @Bindable var studio = doc.soundStudio
        VStack(spacing: 0) {
            AnimatedTabs(options: StudioInspectorTab.allCases, selection: $studio.inspectorTab, fill: true) {
                $0.rawValue
            }
            .padding(7)
            Hairline()
            if studio.comparison.active && studio.comparison.side == .a && studio.inspectorTab != .direction {
                HStack {
                    Text("Hearing A · editing B").font(UI.small).foregroundStyle(UI.label2)
                    Spacer()
                    Button("Hear B") { doc.setSoundCompareSide(.b) }.buttonStyle(PillButtonStyle(compact: true))
                }.padding(.horizontal, UI.inset).padding(.vertical, 6).background(UI.raised)
            }
            ScrollView {
                switch studio.inspectorTab {
                case .mix: mixer
                case .clip:
                    if let id = doc.selectedSound {
                        SoundInspector(doc: doc, id: id)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "waveform").font(.title2)
                            Text("Select a clip in the list or timeline to edit its level, pan and fades.")
                                .font(UI.font).multilineTextAlignment(.center).fixedSize(
                                    horizontal: false, vertical: true)
                        }.foregroundStyle(UI.label2).padding(20).frame(maxWidth: .infinity)
                    }
                case .direction:
                    SoundDirectionEditor(doc: doc, inline: true) { studio.inspectorTab = .mix }
                }
            }.id(studio.inspectorTab)
        }.background(UI.panel)
    }

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 0) {
            SoundOutputMeter(
                meter: doc.soundStudio.meter, preparingMix: doc.preparingAudio || doc.soundStudio.comparison.preparing)
            Hairline()
            VStack(spacing: 6) {
                HStack {
                    SmallCapsLabel("Track levels")
                    Spacer()
                    if doc.soloSound != nil || doc.soundStudio.soloStem != nil {
                        Button("Clear solo") { doc.clearAnySolo() }.buttonStyle(PillButtonStyle(compact: true))
                    }
                    if doc.scene.stemMix != nil {
                        Button("Reset mix") { doc.edit(grow: false) { $0.stemMix = nil } }
                            .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.label2).cursor(.pointingHand)
                            .help("Restore track levels to 0 dB and unmute all tracks")
                    }
                }.frame(height: 22)
                ForEach(SoundStemRole.ordered) { role in
                    SoundStemFader(doc: doc, role: role, count: count(role))
                }
            }.padding(.horizontal, UI.inset).padding(.vertical, 10)
            Hairline()
            SharedRoomControls(doc: doc)
            if doc.scene.soundIntensity != nil
                || (doc.scene.sounds ?? []).contains(where: { ($0.minimumIntensity ?? .sparse) != .sparse })
            {
                Hairline()
                SoundIntensityPicker(doc: doc)
            }
        }
    }

    private func count(_ role: SoundStemRole) -> Int {
        let reference = doc.scene.audio.map { SoundStemRole.resolve($0.role, isReference: true) == role ? 1 : 0 } ?? 0
        return (doc.scene.sounds ?? []).reduce(reference) {
            $0 + (SoundStemRole.resolve($1.role, isReference: false) == role ? 1 : 0)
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
        let label = db <= -59.5 ? "−∞" : String(format: "%+.1f", db)
        HStack(spacing: 6) {
            Image(systemName: SoundStemStyle.symbol(for: role))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint).frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(role.title).font(UI.small.weight(.medium)).foregroundStyle(UI.text)
                Text(mix.isMuted ? "Muted" : soloed ? "Solo" : count == 1 ? "1 clip" : "\(count) clips")
                    .font(UI.monoSmall).foregroundStyle(mix.isMuted ? UI.warning : UI.dim)
            }.frame(width: 61, alignment: .leading).lineLimit(1).minimumScaleFactor(0.87)
            if count == 0 && mix.isNeutral && !soloed {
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
                Slider(
                    value: Binding(
                        get: { db },
                        set: { value in
                            if draft != nil { draft = value } else { setLevel(value) }
                        }
                    ), in: -60...12, step: 0.5,
                    onEditingChanged: { dragging in
                        if dragging { draft = db } else if let v = draft { draft = nil; setLevel(v) }
                    }
                )
                .controlSize(.small).tint(tint)
                .accessibilityLabel("\(role.title) level")
                .accessibilityValue("\(label) decibels")
                .help("Adjust \(role.title) in playback and export")
                Button {
                    doc.setStemGain(role, gain: nil)
                } label: {
                    Text(label).font(UI.monoSmall).foregroundStyle(UI.label2)
                        .frame(width: 40, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("\(label) dB · click to reset to 0 dB")
                    .accessibilityLabel("Reset \(role.title) level to zero decibels")
                HStack(spacing: 0) {
                    IconButton(
                        symbol: mix.isMuted ? "speaker.slash.fill" : "speaker.wave.2",
                        help: "Mute or unmute in playback and export", active: mix.isMuted
                    ) {
                        doc.toggleStemMute(role)
                    }
                    .accessibilityLabel("\(mix.isMuted ? "Unmute" : "Mute") \(role.title)")
                    .accessibilityValue(mix.isMuted ? "Muted" : "Unmuted")
                    IconButton(symbol: "headphones", help: "Listen to this track alone during playback", active: soloed)
                    {
                        doc.toggleStemSolo(role)
                    }
                    .accessibilityLabel("\(soloed ? "Stop soloing" : "Solo") \(role.title)")
                    .accessibilityAddTraits(soloed ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 6).frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 7).fill(soloed ? tint.opacity(0.13) : UI.raised))
            .onChange(of: doc.scene.id) { _, _ in draft = nil }
    }

    private func setLevel(_ db: Double) {
        let gain = SoundStemStyle.linear(fromDB: db)
        if abs(gain - mix.effectiveGain) > 0.0005 { doc.setStemGain(role, gain: gain) }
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
                    .font(.system(size: 10.5)).foregroundStyle(UI.faint)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SmallCapsLabel("Output")
                Spacer()
                Text(preparingMix ? "Preparing audio" : meter.status.label)
                    .font(UI.monoSmall)
                    .foregroundStyle(meter.status == .muted || meter.clipped ? UI.warning : UI.dim)
                if meter.clipped {
                    Button("CLIP") { meter.clearClip() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(UI.onAccent)
                        .padding(.horizontal, 4).frame(height: 15)
                        .background(RoundedRectangle(cornerRadius: 3).fill(UI.danger))
                        .help("Peak reached 0 dBFS · click to reset")
                }
            }
            VStack(spacing: 4) {
                channelBar(label: "L", level: meter.leftDB, peak: meter.peakHoldLeftDB)
                channelBar(label: "R", level: meter.rightDB, peak: meter.peakHoldRightDB)
            }
            HStack {
                Text("−60").font(.system(size: 8.5, design: .monospaced)).foregroundStyle(UI.faint)
                Spacer()
                Text("−24").font(.system(size: 8.5, design: .monospaced)).foregroundStyle(UI.faint)
                Spacer()
                Text("−12").font(.system(size: 8.5, design: .monospaced)).foregroundStyle(UI.faint)
                Spacer()
                Text("0 dBFS").font(.system(size: 8.5, design: .monospaced)).foregroundStyle(UI.faint)
            }
            .padding(.leading, 14)
        }
        .padding(UI.inset)
    }

    private func channelBar(label: String, level: Double, peak: Double) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(UI.dim)
                .frame(width: 10, alignment: .leading)
            GeometryReader { g in
                let w = max(1, g.size.width)
                let fillW = w * norm(level)
                let holdX = w * norm(peak)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5).fill(UI.field)
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(
                            LinearGradient(
                                colors: [UI.success, UI.success, UI.warning, UI.danger],
                                startPoint: .leading, endPoint: .trailing)
                        )
                        .frame(width: fillW)
                    if peak > -58 {
                        Rectangle()
                            .fill(peak >= -0.5 ? UI.danger : UI.text)
                            .frame(width: 2)
                            .offset(x: max(0, min(w - 2, holdX - 1)))
                    }
                }
            }
            .frame(height: 7)
            Text(level <= -59 ? "−∞" : String(format: "%.0f", level))
                .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(UI.dim)
                .monospacedDigit().frame(width: 26, alignment: .trailing)
        }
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
            Toggle(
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
                "A holds the scene’s sound until you leave Sound Studio or switch scenes. Restore replaces the full mix and keeps picture edits."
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
