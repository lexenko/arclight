import AppKit
import ArclightCore
import SwiftUI

struct SoundStemHeaderColumn: View {
    let doc: EditorDocument
    let layout: SoundStemLayout

    var body: some View {
        VStack(spacing: 0) {
            ForEach(layout.rows) { row in
                SoundStemHeaderRow(doc: doc, row: row)
                    .frame(height: TL.stemRowH)
                    .id(row.role)
                    .overlay(alignment: .top) {
                        if row.yOffset > 0 { Hairline() }
                    }
                ForEach(row.visiblePlacements) { placement in
                    SoundPartHeader(doc: doc, placement: placement)
                        .frame(height: TL.stemLaneH)
                        .id(placement.key)
                }
            }
        }
        .background(UI.panel)
    }
}

private struct SoundPartHeader: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    @State private var hover = false

    var body: some View {
        let p = placement
        let tint = UI.stemTint(p.role)
        let selected = doc.soundClipKey(forSelection: doc.moment.auditionClip ?? doc.selectedSound) == p.key
        let dim = p.isAudiblySuppressed
        let solo = p.key.selectionId != nil && doc.soloSound == p.key.selectionId
        HStack(spacing: 3) {
            Capsule().fill(tint.opacity(dim ? 0.25 : 0.7)).frame(width: 2, height: 19).padding(.trailing, 5)
            Button {
                doc.cueStudioClip(p)
            } label: {
                Text(p.displayName).font(UI.small.weight(selected ? .semibold : .medium))
                    .foregroundStyle(p.isMissingMedia ? UI.warning : selected ? UI.text : dim ? UI.dim : UI.label2)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).cursor(.pointingHand)
                .help("Select \(p.displayName) and go to its first sound" + (p.statusText.map { " · " + $0 } ?? ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            if let edit = SoundPartAction(p) {
                SoundPartButton(doc: doc, placement: p, action: edit)
            } else {
                Button {
                    doc.inspectStudioClip(p)
                } label: {
                    Image(systemName: p.isMissingMedia ? "exclamationmark.triangle" : "waveform")
                        .font(UI.small).foregroundStyle(p.isMissingMedia ? UI.warning : tint)
                        .frame(width: 27, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .help("Inspect this audio clip")
                    .accessibilityLabel("Inspect \(p.displayName)")
            }
            IconButton(
                symbol: p.isMutedByClip ? "speaker.slash.fill" : "speaker.wave.1",
                help: p.isMutedByClip ? "Unmute \(p.displayName)" : "Mute \(p.displayName)", active: p.isMutedByClip
            ) {
                doc.editSoundClip(p.key) { $0.mute = $0.mute == true ? nil : true }
            }
            IconButton(symbol: "headphones", help: solo ? "End solo" : "Solo \(p.displayName)", active: solo) {
                guard let id = p.key.selectionId else { return }
                if !solo { doc.inspectStudioClip(p) }
                doc.toggleClipSolo(id)
            }.disabled(p.key.selectionId == nil)
        }
        .padding(.leading, 21).padding(.trailing, 8)
        .frame(maxHeight: .infinity)
        .background(selected ? tint.opacity(0.14) : hover ? UI.hover : .clear)
        .overlay(alignment: .top) { Hairline().opacity(0.55) }
        .onHover { hover = $0 }
    }
}

struct SoundStemHeaderRow: View {
    let doc: EditorDocument
    let row: SoundStemRow
    @State private var showGainPopover = false
    @State private var gainHover = false
    @State private var showOverflow = false
    @State private var draftDB: Double?

    private var role: SoundStemRole { row.role }
    private var tint: Color { SoundStemStyle.tint(for: role) }
    private var mix: SoundStemMix { doc.stemMix(role) }
    private var soloed: Bool { doc.soundStudio.soloStem == role }

    var body: some View {
        let dimmed = mix.isMuted || (doc.soundStudio.soloStem != nil && !soloed)
        HStack(spacing: 4) {
            Button {
                doc.soundStudio.focusedStem = role
                if row.expanded {
                    doc.soundStudio.expandedStems.remove(role)
                } else if !row.placements.isEmpty {
                    doc.soundStudio.expandedStems.insert(role)
                } else {
                    doc.importSound(role: role)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: row.placements.isEmpty ? "plus" : row.expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(UI.label2).frame(width: 12)
                    Image(systemName: SoundStemStyle.symbol(for: role))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(dimmed ? UI.dim : tint).frame(width: 12)
                    Text(role.title).font(UI.small.weight(.semibold)).foregroundStyle(dimmed ? UI.dim : UI.text)
                }.lineLimit(1).minimumScaleFactor(0.9)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 31).contentShape(Rectangle())
            }.buttonStyle(.plain).cursor(.pointingHand)
                .accessibilityLabel(
                    row.placements.isEmpty
                        ? "Import into \(role.title)" : row.expanded ? "Collapse \(role.title)" : "Expand \(role.title)"
                )
                .help(
                    row.placements.isEmpty
                        ? "Import audio…" : row.expanded ? "Collapse \(role.title)" : "Show all \(role.title) clips")
            if !row.placements.isEmpty {
                Button {
                    showOverflow.toggle()
                } label: {
                    let count = row.placements.count
                    let compact = mix.isMuted || soloed || abs(mix.effectiveGain - 1) > 0.01
                    Text(compact ? "\(count)" : count == 1 ? "1 track" : "\(count) tracks")
                        .font(UI.small).foregroundStyle(UI.label2).lineLimit(1).minimumScaleFactor(0.86)
                        .padding(.horizontal, 3).frame(height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand)
                    .accessibilityLabel("Browse all \(row.placements.count) clips in \(role.title)")
                    .help("Browse \(role.title) clips")
                    .fastPopover(isPresented: $showOverflow, edge: .trailing, align: .leading) {
                        SoundStemOverflowPicker(doc: doc, row: row) { showOverflow = false }
                    }
            }
            if mix.isMuted { StudioStemButton(doc: doc, role: role, control: .mute) }
            if soloed { StudioStemButton(doc: doc, role: role, control: .solo) }
            gainButton
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(doc.soundStudio.focusedStem == role ? tint.opacity(0.08) : UI.raised.opacity(0.45))
    }

    private var gainButton: some View {
        let gain = draftDB.map(SoundStemStyle.linear(fromDB:)) ?? mix.effectiveGain
        let active = abs(gain - 1) > 0.01
        let shape = RoundedRectangle(cornerRadius: 5)
        return Button {
            showGainPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                if active, !mix.isMuted || !soloed { Text(SoundStemStyle.shortDB(gain)).font(UI.monoSmall) }
                Image(systemName: "slider.horizontal.3").font(UI.small)
            }
            .foregroundStyle(active || gainHover ? UI.text : UI.dim)
            .padding(.horizontal, 7).frame(height: 26)
            .background(gainHover ? UI.hover : .clear, in: shape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { gainHover = $0 }
        .accessibilityLabel("\(role.title) level")
        .accessibilityValue(AudioClip.dB(gain))
        .help("Adjust \(role.title) level, mute or solo")
        .fastPopover(isPresented: $showGainPopover, edge: .trailing, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(role.title, systemImage: SoundStemStyle.symbol(for: role))
                        .font(UI.small.weight(.semibold)).foregroundStyle(UI.text)
                    Spacer()
                    Text(AudioClip.dB(gain)).font(UI.monoSmall).foregroundStyle(UI.text)
                    StudioStemButton(doc: doc, role: role, control: .mute)
                    StudioStemButton(doc: doc, role: role, control: .solo)
                }
                ThemedSlider(
                    value: Binding(
                        get: { draftDB ?? SoundStemStyle.dB(fromLinear: mix.effectiveGain) },
                        set: { v in
                            let db = abs(v) < 0.6 ? 0 : v
                            if draftDB == nil {
                                doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                            } else {
                                draftDB = db
                            }
                        }
                    ),
                    in: -60...12, tint: tint,
                    onEditingChanged: { editing in
                        if editing {
                            draftDB = SoundStemStyle.dB(fromLinear: mix.effectiveGain)
                        } else if let db = draftDB {
                            doc.setStemGain(role, gain: SoundStemStyle.linear(fromDB: db))
                            draftDB = nil
                        }
                    }
                )
                .accessibilityLabel("\(role.title) stem gain")
                .accessibilityValue(AudioClip.dB(gain))
                HStack {
                    Button("Reset to 0 dB") {
                        draftDB = nil
                        doc.setStemGain(role, gain: nil)
                    }
                    Spacer()
                    Button("Import clip…") {
                        showGainPopover = false
                        doc.importSound(role: role)
                    }
                }.buttonStyle(PillButtonStyle(compact: true))
            }
            .popoverChrome(width: 235)
        }
        .onChange(of: showGainPopover) { _, open in if !open { draftDB = nil } }
    }
}
