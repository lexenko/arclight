import ArclightCore
import SwiftUI

struct SceneInspector: View {
    let doc: EditorDocument
    @Environment(\.inspectorQuery) private var query

    private var fields: [Field] {
        let (w, h) = doc.project.size(for: Scene(id: "_"))
        return Schema.sceneFields.compactMap { f in
            if f.name == "soundIntensity",
                doc.isThumbnail
                    || (doc.scene.soundIntensity == nil
                        && !(doc.scene.sounds ?? []).contains(where: { $0.minimumIntensity != nil }))
            {
                return nil
            }
            if doc.isThumbnail, ["duration", "fps", "audio", "sounds", "loudness", "markers"].contains(f.name) {
                return nil
            }
            switch f.name {
            case "camera", "fog", "post", "stemMix": return nil
            case "size" where doc.isThumbnail:
                return Field(
                    f.name, f.kind, "Artboard size in pixels (YouTube thumbnails: 1280×720).", label: "Size",
                    default: [.number(1280), .number(720)], animatable: false)
            case "size":
                return Field(
                    f.name, f.kind, f.doc, label: "Canvas size", default: [.number(Double(w)), .number(Double(h))],
                    animatable: false)
            case "ambientSky", "ambientGround":
                return Field(f.name, f.kind, f.doc, label: f.name == "ambientSky" ? "Sky tint" : "Ground tint")
            case "fps":
                return Field(
                    f.name, f.kind, f.doc, label: "Frame rate", default: .number(doc.project.fps), animatable: false)
            default: return f
            }
        }
    }

    var body: some View {
        let s = doc.scene
        VStack(alignment: .leading, spacing: 0) {
            InspectorHeader(
                icon: doc.isThumbnail ? "photo" : "film", title: s.name ?? doc.target.artboardId ?? s.id,
                subtitle: doc.isThumbnail ? "Artboard" : "Scene",
                doc: doc.isThumbnail
                    ? "Nothing selected: artboard size, background, look and visual style."
                    : "Nothing selected: scene settings, camera, look and visual style."
            ) {
                Text("rev \(s.rev)").font(UI.monoSmall).foregroundStyle(UI.faint)
                    .help("Revision: goes up every time this is saved (by you or an AI agent)")
            }
            Hairline()
            if matches("direction sound music space intensity visual style theme colours colors fonts palette preset") {
                HStack {
                    ProjectDirectionButton(doc: doc)
                    if Pref.scriptEnabled { ProjectScriptButton(doc: doc) }
                    Spacer()
                }.padding(10)
            }
            let shown = fields.filter { $0.matches(query) }
            let essentials = shown.filter { Self.section(for: $0.name) == .scene }
            let audio = shown.filter { Self.section(for: $0.name) == .audio }
            let light = shown.filter { Self.section(for: $0.name) == .lighting }
            let nameShown = matches("scene name")
            if nameShown || !essentials.isEmpty {
                CollapsibleSection(title: doc.isThumbnail ? "Artboard" : "Scene", forceOpen: !query.isEmpty) {
                    VStack(alignment: .leading, spacing: UI.rowSpacing) {
                        if nameShown {
                            HStack(spacing: 6) {
                                Text("Name").font(UI.small).foregroundStyle(UI.label2).frame(
                                    width: UI.labelWidth, alignment: .leading)
                                TextCommitField(text: s.name ?? "", placeholder: doc.target.artboardId ?? s.id) { v in
                                    if case .artboard(let p, let a) = doc.target {
                                        doc.renameArtboard(a, in: p, v)
                                    } else {
                                        doc.renameScene(s.id, v)
                                    }
                                }
                            }
                        }
                        FieldList(doc: doc, fields: essentials, showAdvanced: !query.isEmpty) { f in
                            doc.slot(.scene, f.name, field: f)
                        }
                    }
                }
            }
            if !audio.isEmpty {
                CollapsibleSection(title: "Scene audio", forceOpen: !query.isEmpty) {
                    FieldList(doc: doc, fields: audio, showAdvanced: !query.isEmpty) { f in
                        doc.slot(.scene, f.name, field: f)
                    }
                }
            }
            if !light.isEmpty || matches("3d camera look grade post fog effects") {
                CollapsibleSection(title: "3D & Look", forceOpen: !query.isEmpty) {
                    VStack(spacing: UI.rowSpacing) {
                        if !doc.isThumbnail {
                            NavRow(
                                icon: "video", title: "Camera",
                                detail: s.camera == nil
                                    ? "none — 3D matches the canvas"
                                    : (s.camera!.keyCount > 0 ? "animated · \(s.camera!.keyCount) keys" : "set")
                            ) {
                                doc.selection = PropHost.cameraSelection
                            }
                        }
                        NavRow(icon: "camera.filters", title: "Look", detail: lookSummary(s)) {
                            doc.selection = PropHost.lookSelection
                        }
                        if !light.isEmpty {
                            FieldList(doc: doc, fields: light, showAdvanced: !query.isEmpty) { f in
                                doc.slot(.scene, f.name, field: f)
                            }
                        }
                    }
                }
            }

        }
    }

    enum Section { case scene, audio, lighting }

    static func section(for field: String) -> Section {
        switch field {
        case "room", "audio", "loudness", "sounds", "soundIntensity": return .audio
        case "ambientSky", "ambientGround": return .lighting
        default: return .scene
        }
    }

    private func matches(_ words: String) -> Bool {
        query.isEmpty || words.split(separator: " ").contains { $0.lowercased().hasPrefix(query) }
            || words.lowercased().contains(query)
    }

    private func lookSummary(_ s: Scene) -> String {
        var parts: [String] = []
        if s.post != nil { parts.append(s.post!.keyCount > 0 ? "grade (animated)" : "grade") }
        if s.fog != nil { parts.append("fog") }
        return parts.isEmpty ? "none" : parts.joined(separator: " · ")
    }
}

private struct NavRow: View {
    let icon: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        NavRowButton(action: action) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(UI.dim).frame(width: 16)
            Text(title).font(UI.font).foregroundStyle(UI.text)
            Text(detail).font(UI.small).foregroundStyle(UI.faint).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.faint)
        }
    }
}
