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
            let summary = StudioStemSummary(doc.scene)
            let roles = doc.mixRoles(in: summary)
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
                        SoundStemFader(doc: doc, role: role, count: summary[role])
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
            if doc.scene.soundIntensity != nil || summary.hasLayeredSounds {
                SoundIntensityPicker(doc: doc, hasTaggedSupport: summary.hasLayeredSounds)
                Hairline()
            }
            ClipDisclosure(title: "Shared room", detail: doc.scene.room?.preset.rawValue.capitalized ?? "Off") {
                SharedRoomControls(doc: doc)
            }
        }
    }
}

private struct SoundIntensityPicker: View {
    let doc: EditorDocument
    let hasTaggedSupport: Bool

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
