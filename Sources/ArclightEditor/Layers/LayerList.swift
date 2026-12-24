import AppKit
import ArclightCore
import SwiftUI

struct NamesColumn: View {
    let doc: EditorDocument
    let rows: [TLRow]
    @Preference(Pref.layerDensity) private var density = LayerDensity.detailed.rawValue
    static let space = "layerNames"
    @State private var renameID: String?
    @Environment(\.notePresenter) private var notes

    static func layer(at y: CGFloat, in rows: [TLRow], height: CGFloat) -> String? {
        guard y >= 0, height > 0, y < CGFloat(rows.count) * height else { return nil }
        let row = rows[Int(y / height)]
        guard row.prop == nil, !LayerTree.isPinned(row.node.id) else { return nil }
        return row.node.id
    }

    var body: some View {
        let ui = doc.layerUI
        let kids = LayerTree.children(doc.scene)
        let order = LayerTree.visualOrder(rows)
        let collapsed = ui.collapsed(doc.scene.id)
        if !doc.playing { ui.thumbTime = doc.viewTime }
        let scene = doc.scene
        let dropAt: (CGFloat) -> LayerTree.Drop? = { y in
            LayerTree.dropZone(scene, rows: rows, y: y, rowH: TL.rowH, collapsed: collapsed, dragging: ui.dragging)
        }
        return LazyVStack(spacing: 0) {
            ForEach(rows) { r in
                NameRow(
                    doc: doc, ui: ui, row: r, childCount: kids[r.node.id]?.count ?? 0,
                    collapsed: collapsed.contains(r.node.id), order: order, thumbTime: ui.thumbTime,
                    detailed: density != LayerDensity.compact.rawValue, renameID: $renameID, dropAt: dropAt
                ).transition(.opacity)
            }
        }
        .coordinateSpace(name: Self.space)
        .timelineContext(at: { Self.layer(at: $0.y, in: rows, height: TL.rowH) }) { id, dismiss in
            if let node = doc.scene.node(id) {
                LayerRowActions(doc: doc, node: node, notes: notes, rename: { renameID = id }, dismiss: dismiss)
            }
        }
        .animation(doc.playing ? nil : Motion.animation(UI.fade), value: rows.map(\.id))
        .onChange(of: doc.selection) { _, s in if s == nil, !doc.multiSelection.isEmpty { doc.multiSelection = [] } }
    }
}

struct LayerListHeader: View {
    let doc: EditorDocument
    @Preference(Pref.layerDensity) private var density = LayerDensity.detailed.rawValue
    @FocusState private var focused: Bool

    var body: some View {
        let ui = doc.layerUI
        let filter = Binding(get: { ui.filter }, set: { ui.filter = $0 })
        let total = doc.scene.nodes.count
        let shown = ui.filter.isEmpty ? total : doc.scene.nodes.filter { LayerTree.matches($0, ui.filter) }.count
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .medium)).foregroundStyle(
                focused ? UI.text : UI.faint)
            TextField("Filter layers", text: filter)
                .textFieldStyle(.plain).font(UI.small).foregroundStyle(UI.text).focused($focused)
                .onExitCommand {
                    ui.filter = ""; focused = false
                }
            if !ui.filter.isEmpty {
                Button {
                    ui.filter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundStyle(UI.dim).frame(
                        width: 16, height: 18
                    ).hitArea()
                }
                .buttonStyle(.plain).help("Clear filter").cursor(.pointingHand)
            }
            if !doc.soloIds.isEmpty {
                Button {
                    doc.soloIds = []
                } label: {
                    HStack(spacing: 3) {
                        Text("SOLO \(doc.soloIds.count)").font(.system(size: 9, weight: .bold)).tracking(0.4)
                        Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(UI.onAccent).padding(.horizontal, 6).frame(height: 16)
                    .background(Capsule().fill(UI.accent)).hitArea()
                }
                .buttonStyle(.plain).help("Solo is on — only solo'd layers show in the viewer. Click to show all.")
                .cursor(.pointingHand)
            } else {
                Text(ui.filter.isEmpty ? "\(total)" : "\(shown)/\(total)").font(UI.monoSmall).foregroundStyle(UI.faint)
                    .help("\(total) layer\(total == 1 ? "" : "s")")
            }
            let detailed = density != LayerDensity.compact.rawValue
            IconButton(
                symbol: detailed ? "rectangle.grid.1x2" : "list.bullet",
                help: detailed ? "Detailed rows — switch to compact" : "Compact rows — switch to detailed"
            ) {
                density = (detailed ? LayerDensity.compact : .detailed).rawValue
                PrefChanges.shared.write(Pref.layerRowHeight, nil)
            }
        }
        .padding(.leading, 10).padding(.trailing, 4)
        .frame(width: TL.nameW, height: TL.rulerH)
    }
}
