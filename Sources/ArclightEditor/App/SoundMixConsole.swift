import ArclightCore
import SwiftUI

struct SoundMixConsole: View {
    let doc: EditorDocument
    var onOpenCompactInspector: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Hairline()
                faderBank
                Hairline()
                SharedRoomControls(doc: doc)
                Hairline()
                SoundIntensityPicker(doc: doc)
                Hairline()
                SoundOutputMeter(meter: doc.soundStudio.meter, preparingMix: doc.preparingAudio)
                Hairline()
                SoundCompareControls(doc: doc, comparison: doc.soundStudio.comparison)
                Hairline()
                SoundClipDisclosure(doc: doc, onOpenCompactInspector: onOpenCompactInspector)
            }
            .padding(.bottom, 20)
        }
        .background(UI.panel)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.vertical.3").font(.system(size: 12)).foregroundStyle(UI.dim)
            Text("Mix Console").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(UI.text)
            if doc.preparingAudio {
                Text("Updating mix").font(UI.monoSmall).foregroundStyle(UI.accent)
            }
            Spacer(minLength: 4)
            if let solo = doc.soundStudio.soloStem {
                Button("Solo: \(solo.title) ×") { doc.clearAnySolo() }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .help("Exit stem solo")
            } else if doc.soloSound != nil {
                Button("Clear solo ×") { doc.clearAnySolo() }
                    .buttonStyle(PillButtonStyle(compact: true))
            }
        }
        .padding(.horizontal, UI.inset).padding(.vertical, 10)
    }

    private var faderBank: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SmallCapsLabel("Stems")
                Spacer()
                if doc.scene.stemMix != nil {
                    Button("Reset all") {
                        doc.edit(grow: false) { $0.stemMix = nil }
                    }
                    .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.dim).cursor(.pointingHand)
                    .help("Reset all stem faders to 0 dB and unmute")
                }
            }
            HStack(spacing: 6) {
                ForEach(SoundStemRole.ordered) { role in
                    SoundStemFader(doc: doc, role: role)
                }
            }
        }
        .padding(UI.inset)
    }
}

struct SoundStemFader: View {
    let doc: EditorDocument
    let role: SoundStemRole

    @State private var draftDB: Double?
    @State private var isEditing = false

    private var mix: SoundStemMix { doc.stemMix(role) }
    private var tint: Color { SoundStemStyle.tint(for: role) }
    private var soloed: Bool { doc.soundStudio.soloStem == role }
    private var dimmed: Bool { doc.soundStudio.soloStem != nil && !soloed }

    private var currentDB: Double {
        draftDB ?? SoundStemStyle.dB(fromLinear: mix.effectiveGain)
    }

    private var displayGain: Double {
        SoundStemStyle.linear(fromDB: currentDB)
    }

    var body: some View {
        VStack(spacing: 6) {
            // Role badge
            VStack(spacing: 2) {
                Image(systemName: SoundStemStyle.symbol(for: role))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mix.isMuted || dimmed ? UI.faint : tint)
                Text(role.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(mix.isMuted || dimmed ? UI.dim : UI.text)
                    .lineLimit(1)
            }

            // Vertical fader track (-60…+12 dB with 0 dB detent and double-click reset)
            GeometryReader { g in
                let h = max(40, g.size.height)
                let norm = max(0, min(1, (currentDB + 60.0) / 72.0))
                let zeroY = h * (1.0 - 60.0 / 72.0)
                let thumbY = h * (1.0 - norm)
                ZStack {
                    // Track slot
                    RoundedRectangle(cornerRadius: 3)
                        .fill(UI.field)
                        .frame(width: 6)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(UI.border, lineWidth: 1))

                    // Filled level bar
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(mix.isMuted || dimmed ? UI.faint.opacity(0.4) : tint.opacity(0.65))
                            .frame(width: 4, height: max(2, h - thumbY))
                    }
                    .padding(.vertical, 1)

                    // 0 dB unity tick
                    Rectangle()
                        .fill(UI.label2.opacity(0.6))
                        .frame(width: 18, height: 1)
                        .position(x: g.size.width / 2, y: zeroY)

                    // Fader cap
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isEditing ? UI.accent : UI.raised)
                        .frame(width: 22, height: 11)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(isEditing ? UI.accent : UI.fieldBorder, lineWidth: 1)
                        )
                        .overlay(
                            Rectangle()
                                .fill(isEditing ? UI.onAccent : tint)
                                .frame(width: 12, height: 1.5)
                        )
                        .position(x: g.size.width / 2, y: min(max(6, thumbY), h - 6))
                }
                .contentShape(Rectangle())
                .cursor(.resizeUpDown)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isEditing {
                                isEditing = true
                                doc.beginGesture()
                            }
                            let frac = 1.0 - Double(value.location.y / h)
                            var db = max(-60, min(12, frac * 72.0 - 60.0))
                            if abs(db) < 0.85 { db = 0 }  // 0 dB unity detent
                            if db <= -59.2 { db = -60 }  // -∞ floor
                            draftDB = db
                        }
                        .onEnded { _ in
                            if let db = draftDB {
                                doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                            }
                            doc.endGesture()
                            draftDB = nil
                            isEditing = false
                        }
                )
                .onTapGesture(count: 2) {
                    draftDB = nil
                    doc.setStemGain(role, gain: nil)
                }
            }
            .frame(height: 112)
            .accessibilityElement()
            .accessibilityLabel("\(role.title) stem fader")
            .accessibilityValue(AudioClip.dB(displayGain))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 1.0 : -1.0
                let next = max(-60, min(12, currentDB + step))
                doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: next))
            }

            // Readout
            Text(currentDB <= -59.5 ? "−∞" : String(format: "%@%.1f", currentDB >= 0 ? "+" : "−", abs(currentDB)))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(isEditing ? UI.accent : (abs(currentDB) > 0.05 ? UI.text : UI.dim))
                .monospacedDigit()
                .frame(height: 14)

            // M / S buttons
            HStack(spacing: 3) {
                Button {
                    doc.toggleStemMute(role)
                } label: {
                    Text("M")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(mix.isMuted ? UI.onAccent : UI.dim)
                        .frame(maxWidth: .infinity).frame(height: 18)
                        .background(RoundedRectangle(cornerRadius: 4).fill(mix.isMuted ? UI.warning : UI.field))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4).stroke(mix.isMuted ? .clear : UI.border, lineWidth: 1))
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .help("Mute \(role.title) stem")

                Button {
                    doc.toggleStemSolo(role)
                } label: {
                    Text("S")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(soloed ? UI.onAccent : UI.dim)
                        .frame(maxWidth: .infinity).frame(height: 18)
                        .background(RoundedRectangle(cornerRadius: 4).fill(soloed ? tint : UI.field))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(soloed ? .clear : UI.border, lineWidth: 1))
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                .help("Solo \(role.title) stem (monitor only)")
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 7).fill(UI.raised.opacity(0.6)))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(doc.soundStudio.focusedStem == role ? tint.opacity(0.6) : UI.border, lineWidth: 1)
        )
        .onChange(of: doc.scene.id) { _, _ in
            if isEditing { doc.endGesture() }
            draftDB = nil
            isEditing = false
        }
        .onDisappear {
            if isEditing {
                doc.endGesture()
                draftDB = nil
                isEditing = false
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SmallCapsLabel("A / B Compare")
                Spacer()
                if comparison.preparing {
                    ProgressView().controlSize(.mini)
                }
                if comparison.active {
                    Button("Exit") { doc.endSoundComparison() }
                        .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.dim).cursor(.pointingHand)
                }
            }

            HStack(spacing: 6) {
                Button(comparison.hasBaseline ? "Update A" : "Set A") {
                    doc.captureSoundBaseline()
                }
                .buttonStyle(PillButtonStyle(compact: true))
                .help("Freeze the current mix as Snapshot A for matched-loudness comparison")

                if comparison.hasBaseline {
                    AnimatedTabs(
                        options: SoundComparisonSide.allCases,
                        selection: Binding(
                            get: { comparison.side },
                            set: { doc.setSoundCompareSide($0) }
                        ),
                        fill: true
                    ) { side in
                        side == .a ? "A" : (comparison.candidateLabel ?? "B (Live)")
                    }
                    .help("Switch A / B at matched loudness (⇧⌘B)")
                }
            }

            if comparison.active {
                if let match = comparison.match {
                    HStack(spacing: 6) {
                        Text(match.status.label)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(match.status.isMatched ? UI.label2 : UI.warning)
                            .lineLimit(1)
                        Spacer()
                        if comparison.isWindowPreview {
                            Text("Window preview").help(
                                "Long scenes use a short listening window. Scene loudness normalization applies on export."
                            )
                            .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(UI.dim)
                        }
                    }
                }
                if let err = comparison.error {
                    Text(err).font(UI.small).foregroundStyle(UI.warning)
                }
                Toggle(
                    "Original levels (unmatched)",
                    isOn: Binding(
                        get: { comparison.originalLevels },
                        set: { comparison.originalLevels = $0 }
                    )
                )
                .font(.system(size: 11)).foregroundStyle(UI.dim)
            } else {
                Text("Freeze A before tweaking, then switch A / B at matched loudness (⇧⌘B).")
                    .font(.system(size: 10.5)).foregroundStyle(UI.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(UI.inset)
    }
}

struct SoundClipDisclosure: View {
    let doc: EditorDocument
    var onOpenCompactInspector: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(
                title: "Clip controls",
                collapsible: onOpenCompactInspector == nil,
                open: doc.soundStudio.showClipControls
            ) {
                if let onOpenCompactInspector {
                    onOpenCompactInspector()
                } else {
                    withMotion(UI.snappy) { doc.soundStudio.showClipControls.toggle() }
                }
            }
            if onOpenCompactInspector == nil && doc.soundStudio.showClipControls {
                if let id = doc.selectedSound {
                    SoundInspector(doc: doc, id: id)
                } else {
                    Text("Select any sound clip on the timeline to shape its tone, space, pan, and fades.")
                        .font(UI.small).foregroundStyle(UI.dim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, UI.inset).padding(.bottom, 12)
                }
            }
        }
    }
}

/// Compact horizontal Mix tray used at narrow window widths when the right dock is hidden.
struct SoundMixCompactTray: View {
    let doc: EditorDocument
    let onOpenClipPopover: () -> Void
    @State private var showRoom = false

    var body: some View {
        HStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                badges(showTitles: true)
                badges(showTitles: false)
            }
            Spacer(minLength: 4)
            Button("Room") { showRoom.toggle() }
                .buttonStyle(PillButtonStyle(compact: true))
                .fastPopover(isPresented: $showRoom, edge: .top, align: .trailing) {
                    SharedRoomControls(doc: doc).frame(width: 300)
                }
            Button("Clip controls") { onOpenClipPopover() }
                .buttonStyle(PillButtonStyle(compact: true))
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(UI.panel)
    }

    private func badges(showTitles: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(SoundStemRole.ordered) { role in
                let mix = doc.stemMix(role)
                let tint = SoundStemStyle.tint(for: role)
                HStack(spacing: 4) {
                    Image(systemName: SoundStemStyle.symbol(for: role))
                        .font(.system(size: 10)).foregroundStyle(mix.isMuted ? UI.faint : tint)
                    if showTitles {
                        Text(role.title).font(UI.small.weight(.medium)).foregroundStyle(mix.isMuted ? UI.dim : UI.text)
                    }
                    let level = SoundStemStyle.shortDB(mix.effectiveGain)
                    Text(showTitles ? level : level.replacingOccurrences(of: " dB", with: ""))
                        .font(UI.monoSmall).foregroundStyle(UI.dim)
                }
                .padding(.horizontal, showTitles ? 7 : 4).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 5).fill(UI.raised))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(UI.border, lineWidth: 1))
                .help("\(role.title) · \(SoundStemStyle.shortDB(mix.effectiveGain))")
            }
        }
        .fixedSize()
    }
}
