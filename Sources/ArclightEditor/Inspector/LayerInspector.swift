import AppKit
import ArclightCore
import SwiftUI

struct LayerInspector: View {
    let doc: EditorDocument
    let node: Node
    @AppStorage("inspector.showAll") private var showAll = false
    @Environment(\.inspectorQuery) private var query

    var body: some View {
        let schema = Schema.node(node.type)
        VStack(alignment: .leading, spacing: 0) {
            InspectorHeader(
                icon: schema?.icon ?? symbol(for: node.type), title: node.name ?? node.id,
                subtitle: schema?.label ?? node.type, doc: schema?.doc ?? ""
            ) {
                LayerActions(doc: doc, node: node)
            }
            Hairline()
            if query.isEmpty {
                AnimatedTabs(options: [false, true], selection: $showAll, fill: true) {
                    $0 ? "All properties" : "Essentials"
                }.padding(9)
            }
            let expanded = showAll || !query.isEmpty
            if expanded, !doc.isThumbnail, query.isEmpty || "timing in out".contains(query) {
                TimingSection(doc: doc, node: node)
            }
            InspectorSection(
                doc: doc, title: "Transform", host: .node(node.id),
                fields: (Schema.transform + Schema.motionCommon).filter { expanded || !$0.advanced })
            ForEach(InspectorLayout.sections(for: node.type), id: \.0) { title, fields in
                section(title, fields.filter { InspectorLayout.relevant($0, node) })
            }
            if expanded, Schema.effectTypes.contains(node.type) || node.type == "group",
                query.isEmpty
                    || "effects blend clip mask outline shadow glow blur adjust grain key duotone boil".contains(query)
            {
                InspectorSection(
                    doc: doc, title: "Effects", host: .node(node.id), fields: Schema.layerEffects + Schema.motionEffects
                )
            }
            if expanded { CustomSection(doc: doc, node: node) }
        }
        .animation(Motion.tabs, value: showAll)
    }

    @ViewBuilder private func section(_ title: String, _ fields: [Field]) -> some View {
        if fields.count == 1, let f = fields.first, case .object(let o) = f.kind {
            if f.matches(query) || title.lowercased().contains(query) {
                ObjectSection(
                    doc: doc, slot: doc.slot(.node(node.id), f.name, field: f), schema: o, asSection: true, title: title
                )
                Hairline()
            }
        } else if !fields.isEmpty {
            InspectorSection(doc: doc, title: title, host: .node(node.id), fields: fields)
        }
    }
}

private struct TimingSection: View {
    let doc: EditorDocument
    let node: Node

    var body: some View {
        CollapsibleSection(title: "Timing", trailing: AnyView(setButtons)) {
            VStack(alignment: .leading, spacing: 4) {
                MetaField(label: "In", value: node.start, unit: "s") { v in
                    doc.apply([["op": "set", "id": .string(node.id), "in": v.map { .number($0) } ?? .null]])
                }
                MetaField(label: "Out", value: node.end, unit: "s") { v in
                    doc.apply([["op": "set", "id": .string(node.id), "out": v.map { .number($0) } ?? .null]])
                }
                Text("Seconds in the scene where the layer appears and disappears. Empty = whole scene.")
                    .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var setButtons: some View {
        HStack(spacing: 0) {
            IconButton(symbol: "arrow.right.to.line", help: "Set in point to the playhead (I)") {
                doc.apply([
                    ["op": "set", "id": .string(node.id), "in": .number((doc.time * doc.fps).rounded() / doc.fps)]
                ])
            }
            IconButton(symbol: "arrow.left.to.line", help: "Set out point to the playhead (O)") {
                doc.apply([
                    ["op": "set", "id": .string(node.id), "out": .number((doc.time * doc.fps).rounded() / doc.fps)]
                ])
            }
        }
    }
}

private struct LayerActions: View {
    let doc: EditorDocument
    let node: Node

    var body: some View {
        HStack(spacing: 0) {
            if !doc.isThumbnail { AnimateMenu(doc: doc, node: node) }
            if node.props.values.contains(where: { $0.keyCount > 0 }) {
                IconButton(
                    symbol: "arrow.counterclockwise", help: "Clear all keyframes on this layer (keeps current values)"
                ) { doc.clearAllAnimation(node.id) }
            }
            IconButton(symbol: "plus.square.on.square", help: "Duplicate (⌘D)") { doc.duplicateSelection() }
            IconButton(symbol: "trash", help: "Delete (⌫)") { doc.deleteSelection() }
        }
    }
}

private struct AnimateMenu: View {
    let doc: EditorDocument
    let node: Node
    @State private var popover = false
    @State private var changingText = false
    @State private var hover = false

    private var groups: [AnimationPreset.Group] {
        node.type == "text" ? [.emphasis, .entrance, .exit] : AnimationPreset.Group.allCases
    }

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "wand.and.stars").font(.system(size: 10.5))
                Text("Animate").font(.system(size: 11.5, weight: .medium))
            }
            .outlinedChip(hover: hover || popover, padding: 8, height: 22, cornerRadius: 5)
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }.cursor(.pointingHand)
        .help("Add a ready-made animation at the playhead (exits end at the out point)")
        .padding(.trailing, 4)
        .fastPopover(isPresented: $popover, edge: .leading, align: .leading) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if TextChangeEdit.supports(node) {
                        PopoverMenuSection("Text")
                        PopoverMenuRow(title: "Change text…", detail: "Keep matching words or letters") {
                            popover = false
                            doc.playing = false
                            changingText = true
                        }
                    }
                    ForEach(groups, id: \.self) { g in
                        let presets = AnimationPresets.all.filter { $0.group == g && $0.applies(node) }
                        if !presets.isEmpty {
                            PopoverMenuSection(g.rawValue)
                            ForEach(presets) { p in
                                PopoverMenuRow(title: p.title, trailing: "\(fmt(p.duration)) s") {
                                    popover = false
                                    apply(p)
                                }
                            }
                        }
                    }
                }
                .padding(6)
            }
            .frame(width: 240)
            .frame(maxHeight: 340)
        }
        .sheet(isPresented: $changingText) { TextChangeEditor(doc: doc, node: node).themedRoot() }
    }

    private func apply(_ p: AnimationPreset) {
        let at = AnimationPresets.startTime(p, node: node, sceneTime: doc.time, sceneDuration: doc.scene.duration)
        let props = p.make(node, at, doc.fps)
        guard !props.isEmpty else { return }
        doc.applyProps(node.id, props)
        doc.flash(
            "\(p.group.rawValue): \(p.title) at \(fmt((doc.sceneTime(.node(node.id), local: at) * 100).rounded() / 100)) s"
        )
    }
}

private struct CustomSection: View {
    let doc: EditorDocument
    let node: Node
    @State private var adding = false
    @Environment(\.inspectorQuery) private var query

    var body: some View {
        let known = Set(Schema.fields(for: node.type).map(\.name))
        let custom = node.props.keys.filter {
            !known.contains($0) && (query.isEmpty || $0.lowercased().contains(query))
        }.sorted()
        if query.isEmpty || !custom.isEmpty {
            CollapsibleSection(
                title: "Custom",
                trailing: AnyView(
                    IconButton(symbol: "plus", help: "Add a custom property", active: adding) { adding.toggle() }
                        .fastPopover(isPresented: $adding, edge: .leading, align: .trailing) {
                            CustomPropertyForm(doc: doc, nodeID: node.id) { adding = false }
                        }
                        .onChange(of: node.id) { _, _ in adding = false }
                ),
                forceOpen: !query.isEmpty
            ) {
                VStack(spacing: UI.rowSpacing) {
                    ForEach(custom, id: \.self) { k in row(k) }
                    if custom.isEmpty {
                        Text(
                            "Your own data on this layer (for expressions or tools). Start the name with _ so it isn't flagged as a typo."
                        )
                        .font(UI.small).foregroundStyle(UI.dim).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func row(_ k: String) -> some View {
        HStack(spacing: 6) {
            Text(k).font(UI.mono).foregroundStyle(k.hasPrefix("_") ? UI.label2 : UI.warning).lineLimit(1).frame(
                width: UI.labelWidth, alignment: .leading
            )
            .help(
                k.hasPrefix("_")
                    ? "Custom data" : "Not a known property of \(node.type) — custom data should start with _")
            CodeField(title: k, text: node.props[k].map { prettyJSON($0.json) } ?? "", badge: "{ }") { str in
                guard let j = JSONValue.parse(str) ?? (str.isEmpty ? nil : .string(str)), let p = try? Prop(json: j)
                else { return "Not valid JSON" }
                doc.setRaw(node.id, k, p); return nil
            }
            IconButton(symbol: "minus", help: "Remove") { doc.setRaw(node.id, k, nil) }
        }
    }
}

private struct CustomPropertyForm: View {
    let doc: EditorDocument
    let nodeID: String
    let dismiss: () -> Void
    @State private var name = ""
    @State private var value = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add property").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
            ThemedTextField(placeholder: "_name", text: $name, mono: true)
                .accessibilityLabel("Property name")
            ThemedTextField(placeholder: "JSON value or text", text: $value, mono: true, onSubmit: add)
                .accessibilityLabel("Property value")
            HStack {
                Spacer()
                Button("Cancel", action: dismiss)
                Button("Add", action: add).buttonStyle(PillButtonStyle(primary: true, compact: true))
                    .disabled(name.isEmpty)
            }
        }.popoverChrome(width: 278)
    }

    private func add() {
        guard !name.isEmpty else { return }
        let json = JSONValue.parse(value) ?? .string(value)
        guard let prop = try? Prop(json: json) else {
            doc.flash("Invalid property value")
            return
        }
        doc.setRaw(nodeID, name, prop)
        dismiss()
    }
}
