import AppKit
import ArclightCore
import SwiftUI

struct SoundInspectorHeader: View {
    let doc: EditorDocument
    let id: String
    let source: ResolvedSoundClip
    let info: (AudioClip, AudioFileCache.Entry)?
    let showsAudition: Bool
    @Environment(\.notePresenter) private var notes

    private var ref: AudioRef { source.ref }
    private var key: SoundClipKey { source.key }
    private var role: SoundStemRole { source.role }
    private var isReference: Bool { source.isReference }

    var body: some View {
        let file = (ref.src as NSString).lastPathComponent
        let studio = doc.soundStudio.active
        let excluded = !isReference && !doc.scene.includesSound(ref)
        if studio {
            studioHeader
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
                    SoundInstrumentPicker(doc: doc, key: key, part: part)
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

        if showsAudition { audition }
        Hairline()
    }

    private var audition: some View {
        let studio = doc.soundStudio.active
        return HStack(spacing: 6) {
            if studio {
                StudioAuditionButton(doc: doc, id: id, ref: ref).disabled(info == nil)
            } else {
                roleMenu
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

    private var roleMenu: some View {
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

    private var studioHeader: some View {
        let name = isReference ? (ref.src as NSString).lastPathComponent : id
        let tint = UI.stemTint(role)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: SoundStemStyle.symbol(for: role)).font(UI.small).foregroundStyle(tint)
                Text(name).font(UI.font.weight(.semibold)).foregroundStyle(UI.text).lineLimit(1)
                    .truncationMode(.middle).help("\(name)\n\(ref.src)")
                Spacer(minLength: 0)
                roleMenu.fixedSize()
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
