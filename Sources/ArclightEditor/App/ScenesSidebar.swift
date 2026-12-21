import AppKit
import ArclightCore
import SwiftUI

struct ScenesSidebar: View {
    let doc: EditorDocument
    @State private var compact = false
    @State private var agentScene: String?
    @State private var hover: String?
    @State private var pendingDeletion: ArclightCore.Scene?
    @State private var renaming: String?
    @Namespace private var ns
    @State private var dragging: String?
    @State private var dragY: CGFloat = 0
    @State private var frames: [String: CGRect] = [:]

    var body: some View {
        let scenes = doc.scenes
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Scenes", trailing: AnyView(NewSceneMenu(doc: doc)))
                .task(id: doc.activity.last?.id) {
                    agentScene = nil
                    guard Pref.panelEnabled, let event = doc.activity.last, event.source == ChangeSource.ai.rawValue,
                        event.ok, let scene = event.scene, let date = Timestamp.parse(event.time)
                    else { return }
                    let seconds = 3 - Date().timeIntervalSince(date)
                    guard seconds > 0, seconds <= 4 else { return }
                    agentScene = scene
                    try? await Task.sleep(for: .seconds(seconds))
                    if !Task.isCancelled { agentScene = nil }
                }
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(scenes.enumerated()), id: \.element.id) { i, s in
                        row(s, index: i, count: scenes.count).transition(Motion.row)
                            .background {
                                if dragging != nil {
                                    GeometryReader { g in
                                        Color.clear.preference(
                                            key: RowFrames.self, value: [s.id: g.frame(in: .named(Self.space))])
                                    }
                                }
                            }
                            .opacity(dragging == s.id ? 0.45 : 1)
                    }
                }
                .overlay(alignment: .topLeading) { dropLine }
                .coordinateSpace(name: Self.space)
                .onPreferenceChange(RowFrames.self) { frames = $0 }
                .padding(.horizontal, 6)
                .animation(Motion.snappy, value: doc.target)
                .animation(Motion.snappy, value: scenes.map(\.id))
                if !doc.recoveryDrafts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recovery drafts").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                        Text("Excluded from all-scenes exports.").font(UI.small).foregroundStyle(UI.dim)
                        ForEach(doc.recoveryDrafts, id: \.id) { draft in
                            Button {
                                doc.open(scene: draft.id)
                            } label: {
                                Label(draft.name ?? draft.id, systemImage: "doc.on.doc").lineLimit(1)
                            }
                            .buttonStyle(.plain).help(draft.id)
                            .foregroundStyle(doc.target == .scene(draft.id) ? UI.accent : UI.text)
                            if doc.target == .scene(draft.id) {
                                Button("Include in Scenes") { doc.includeRecoveryDraft(draft.id) }
                                    .buttonStyle(PillButtonStyle(compact: true))
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                if scenes.count == 1 {
                    Text(
                        "A video can have several scenes. Add one with + (⇧⌘N); double-click a scene to rename it, drag it to change the order."
                    )
                    .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.top, 10)
                }
            }
        }
        .background(UI.panel)
        .confirmationDialog(
            "Delete scene “\(pendingDeletion?.name ?? pendingDeletion?.id ?? "")”?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible, presenting: pendingDeletion
        ) { scene in
            Button("Delete Scene", role: .destructive) {
                guard doc.scenes.contains(scene) else { doc.flash("Scene changed. Review it before deleting."); return }
                doc.deleteScene(scene.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { scene in
            Text("This removes \(scene.id) from the project. You can’t undo this action.")
        }
        .onGeometryChange(for: Bool.self) {
            $0.size.width < 202
        } action: {
            compact = $0
        }
    }

    @ViewBuilder private func row(_ s: Scene, index i: Int, count: Int) -> some View {
        let selected = doc.target == .scene(s.id)
        Group {
            if renaming == s.id {
                HStack(spacing: 8) {
                    if !compact {
                        SceneThumb(doc: doc, scene: s)
                            .frame(width: 56, height: 56 * CGFloat(canvasRatio(s)))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        RenameField(initial: s.name ?? s.id, placeholder: "Scene name") { n in
                            renaming = nil
                            if let n, n != (s.name ?? s.id) { doc.renameScene(s.id, n) }
                        }
                        Text("\(fmt(s.duration))s · \(s.nodes.count) layers").font(UI.monoSmall)
                            .foregroundStyle(UI.dim).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                SceneRowLabel(
                    doc: doc, scene: s, rev: s.rev, name: s.name ?? s.id, duration: s.duration, layers: s.nodes.count,
                    ratio: canvasRatio(s), selected: selected, compact: compact
                )
                .equatable()
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 6).fill(UI.selected).matchedGeometryEffect(id: "selected", in: ns)
            } else if hover == s.id {
                RoundedRectangle(cornerRadius: 6).fill(UI.hover)
            }
        }
        .hitArea()
        .overlay(alignment: .leading) {
            if agentScene == s.id {
                Capsule().fill(UI.ai).frame(width: 3, height: 24).help("Recent agent activity in this scene")
            }
        }
        .onHover { h in hover = h ? s.id : nil }
        .cursor(.pointingHand)
        .onClick(enabled: renaming != s.id) { count in
            if count >= 2 { renaming = s.id } else if !selected { endEditing(); doc.open(scene: s.id) }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
                .onChanged { g in
                    guard renaming != s.id, count > 1 else { return }
                    if dragging == nil { dragging = s.id }
                    dragY = g.location.y
                }
                .onEnded { _ in
                    guard let id = dragging else { return }
                    let to = dropIndex
                    dragging = nil
                    frames = [:]
                    withMotion(Motion.snappy) { doc.moveScene(id, to: to) }
                }
        )
        .help("Click to open · double-click to rename · drag to reorder · right-click for more")
        .contextMenu {
            Button("Rename") { renaming = s.id }
            Button("Move Up") { withMotion(Motion.snappy) { doc.moveScene(s.id, to: i - 1) } }.disabled(i == 0)
            Button("Move Down") { withMotion(Motion.snappy) { doc.moveScene(s.id, to: i + 2) } }
                .disabled(i >= count - 1)
            Button("Duplicate") { doc.duplicateScene(s.id) }
            Button("Save as Template…") { LibrarySheets.saveTemplate(doc, scene: s.id) }
            Divider()
            Button("Delete…") { pendingDeletion = s }.disabled(count < 2)
        }
    }

    private static let space = "scenes-list"

    private var dropIndex: Int {
        let ids = doc.scenes.map(\.id)
        var last: Int?
        for (i, id) in ids.enumerated() {
            guard let f = frames[id] else { continue }
            if f.midY > dragY { return i }
            last = i
        }
        return (last ?? ids.count - 1) + 1
    }

    @ViewBuilder private var dropLine: some View {
        if let id = dragging, let from = doc.scenes.firstIndex(where: { $0.id == id }) {
            let ids = doc.scenes.map(\.id), to = dropIndex
            if to != from, to != from + 1 {
                let y =
                    (to < ids.count ? frames[ids[to]].map { $0.minY - 1 } : nil) ?? (frames[ids[to - 1]]?.maxY ?? 0) + 1
                RoundedRectangle(cornerRadius: 1).fill(UI.accent).frame(height: 2)
                    .padding(.horizontal, 4).offset(y: y - 1).allowsHitTesting(false)
            }
        }
    }

    private func canvasRatio(_ s: Scene) -> Double {
        let (w, h) = doc.project.size(for: s)
        return min(1, Double(h) / Double(max(w, 1)))
    }
}

private struct RowFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

private struct NewSceneMenu: View {
    let doc: EditorDocument
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover || popover ? UI.hover : .clear))
                .hitArea()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help("New scene (⇧⌘N) or from a template (⌥⌘N)").cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuRow(title: "New Scene", symbol: "plus", trailing: "⇧⌘N") {
                    popover = false
                    doc.newScene()
                }
                PopoverMenuRow(title: "New Scene from Template…", symbol: "square.stack.3d.up", trailing: "⌥⌘N") {
                    popover = false
                    LibrarySheets.templates(doc, mode: .newScene)
                }
            }
            .padding(6)
            .frame(width: 225)
        }
    }
}

private struct SceneRowLabel: View, Equatable {
    let doc: EditorDocument
    let scene: Scene
    let rev: Int
    let name: String
    let duration: Double
    let layers: Int
    let ratio: Double
    let selected: Bool
    let compact: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.scene.id == b.scene.id && a.rev == b.rev && a.name == b.name && a.duration == b.duration
            && a.layers == b.layers && a.ratio == b.ratio && a.selected == b.selected && a.compact == b.compact
    }

    var body: some View {
        HStack(spacing: 8) {
            if !compact {
                SceneThumb(doc: doc, scene: scene)
                    .frame(width: 56, height: 56 * CGFloat(ratio))
                    .opacity(selected ? 1 : 0.85)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(UI.font).foregroundStyle(UI.text).lineLimit(1)
                Text("\(fmt(duration))s · \(layers) layers").font(UI.monoSmall).foregroundStyle(UI.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}
