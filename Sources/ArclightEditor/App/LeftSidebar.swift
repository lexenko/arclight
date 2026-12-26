import AppKit
import ArclightCore
import SwiftUI

struct LeftSidebar: View {
    let doc: EditorDocument

    struct Tab { let id, title, help: String }
    static let tabs = [
        Tab(id: "scenes", title: "Scenes", help: "Scenes in this project"),
        Tab(id: "assets", title: "Assets", help: "Images, audio and fonts in this project"),
        Tab(
            id: "history", title: "History",
            help: "Saved versions of the current scene — yours and the AI's. Restore or compare any of them."),
    ]

    private var tabs: [Tab] {
        guard doc.isThumbnail else { return Self.tabs }
        var t = Self.tabs
        t[0] = Tab(
            id: "scenes", title: "Thumbnails", help: "Thumbnail pages and their artboards")
        t[2] = Tab(
            id: "history", title: "History", help: "Saved versions of the current thumbnail page — yours and the AI's.")
        return t
    }

    private var current: String { Self.tabs.contains { $0.id == doc.leftTab } ? doc.leftTab : "scenes" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.id) { tab($0) }
            }
            .tabIndicator(for: current)
            .tabRail()
            .padding(7)
            Hairline()
            TabPage(selection: current) { page(current) }
        }
        .background(UI.panel)
        .task(priority: .utility) {
            if current != "assets" { await BrowserAssets.prepare(for: doc) }
        }
    }

    @ViewBuilder private func page(_ id: String) -> some View {
        switch id {
        case "history": HistoryPanel(doc: doc)
        case "assets": AssetsPanel(doc: doc)
        default: WorkspaceList(doc: doc)
        }
    }

    private func select(_ id: String) {
        ClickTrace.fired("sidebar tab \(id)")
        guard id != current else { return }
        doc.leftTab = id
    }

    private func tab(_ t: Tab) -> some View {
        let on = current == t.id
        return Button {
            select(t.id)
        } label: {
            Text(t.title).font(.system(size: 12, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
                .tabPill(selected: on, padding: 0, height: 24, gap: 1, hitHeight: 26)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .buttonStyle(TracedPlainButtonStyle(name: "tab \(t.id)")).cursor(.pointingHand).help(t.help).accessibilityLabel(
            t.title)
    }
}

private struct WorkspaceList: View {
    let doc: EditorDocument
    @State private var built: Set<Workspace> = []

    var body: some View {
        let ws = doc.workspace
        ZStack {
            if built.contains(.motion) || ws == .motion { shown(ScenesSidebar(doc: doc), ws == .motion) }
            if built.contains(.thumbnail) || ws == .thumbnail { shown(ThumbnailsSidebar(doc: doc), ws == .thumbnail) }
        }
        .onAppear { built.insert(ws) }
        .onChange(of: ws) { _, w in built.insert(w) }
    }

    private func shown<V: View>(_ v: V, _ on: Bool) -> some View {
        v.opacity(on ? 1 : 0).allowsHitTesting(on).accessibilityHidden(!on)
    }
}
