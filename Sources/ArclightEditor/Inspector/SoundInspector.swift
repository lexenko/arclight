import AppKit
import ArclightCore
import SwiftUI

struct SoundInspector: View {
    let doc: EditorDocument
    let id: String
    @Environment(\.inspectorQuery) private var query

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let source = doc.resolvedClip(for: id) {
                let info = doc.soundClip(source.ref)
                let fields = SoundInspectorFields(
                    isReference: source.isReference, looping: source.ref.loop == true, query: query)
                SoundInspectorHeader(doc: doc, id: id, source: source, info: info, showsAudition: fields.showsAudition)
                let span = info.map { $0.0.audibleEnd - $0.0.audibleStart } ?? doc.scene.duration
                mixRows(fields.parameters, key: source.key, ref: source.ref, span: span)
                if fields.showsTiming { timing(source, fields: fields, clip: info?.0) }
                if fields.showsToneAndSpace {
                    ClipDisclosure(title: "Tone & space", detail: source.ref.space?.capitalized ?? "") {
                        SoundSpaceControl(doc: doc, key: source.key, ref: source.ref, clip: info?.0)
                        SoundToneControl(doc: doc, key: source.key, ref: source.ref)
                        SoundRoomSendControl(doc: doc, key: source.key, ref: source.ref)
                    }
                }
                if fields.showsAdvanced { advanced(source, fields: fields) }
            }
        }.id([doc.scene.id, id])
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

    private func timing(_ source: ResolvedSoundClip, fields: SoundInspectorFields, clip: AudioClip?) -> some View {
        let ref = source.ref
        return ClipDisclosure(title: "Timing & repeat", detail: SoundRepeatMode(ref).rawValue) {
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
                fieldList(fields.timing, root: fields.root, index: source.index)
                if !source.isReference {
                    SoundFollowLayerPicker(doc: doc, id: id, clip: ref)
                } else {
                    Text("Scene audio drives ducking when its role is Voice.").font(UI.small).foregroundStyle(
                        UI.dim)
                }
            }.padding(.horizontal, UI.inset)
            SoundRepeatControl(doc: doc, key: source.key, ref: ref, clip: clip)
        }
    }

    private func advanced(_ source: ResolvedSoundClip, fields: SoundInspectorFields) -> some View {
        let ref = source.ref
        return ClipDisclosure(title: "Source & advanced") {
            VStack(alignment: .leading, spacing: 8) {
                if fields.showsIntensity {
                    SmallCapsLabel("Play from intensity")
                    AnimatedTabs(
                        options: SoundIntensity.allCases,
                        selection: Binding(
                            get: { ref.minimumIntensity ?? .sparse },
                            set: { choice in
                                doc.editSoundClip(source.key) { $0.minimumIntensity = choice == .sparse ? nil : choice }
                            }), fill: true
                    ) { $0.rawValue.capitalized }
                    .help("Choose the lowest intensity that plays this clip. Voice always plays unless muted.")
                }
                fieldList(fields.source, root: fields.root, index: source.index)
                    .environment(\.inspectorIndent, UI.labelWidth - 48)
                fieldList(fields.advanced, root: fields.root, index: source.index)
                if !source.isReference, fields.showsDuckingHelp, doc.scene.audio == nil {
                    Text("Add scene voiceover to use ducking").font(UI.small).foregroundStyle(UI.dim)
                }
            }.padding(.horizontal, UI.inset).padding(.bottom, 12)
        }
    }

    @ViewBuilder private func fieldList(_ fields: [Field], root: Field?, index: Int?) -> some View {
        if let field = root {
            let slot = doc.slot(.scene, field.name, field: field)
            FieldList(doc: doc, fields: fields, showAdvanced: true) { f in
                if let index { return doc.child(slot, [String(index), f.name], f) }
                return doc.child(slot, f)
            }
        }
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
