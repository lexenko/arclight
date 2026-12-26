import AppKit
import ArclightCore
import SwiftUI

struct LeftSidebar: View {
    let doc: EditorDocument
    @Namespace private var tabNS
    @State private var forward = true

    struct Tab { let id, title, icon, help: String }
    static let tabs = [
        Tab(id: "scenes", title: "Scenes", icon: "film", help: "Scenes in this project"),
        Tab(id: "assets", title: "Assets", icon: "photo.on.rectangle", help: "Images, audio and fonts in this project"),
        Tab(
            id: "history", title: "History", icon: "clock.arrow.circlepath",
            help: "Saved versions of the current scene — yours and the AI's. Restore or compare any of them."),
    ]

    private var tabs: [Tab] {
        guard doc.isThumbnail else { return Self.tabs }
        var t = Self.tabs
        t[0] = Tab(
            id: "scenes", title: "Thumbnails", icon: "photo.on.rectangle.angled",
            help: "Thumbnail pages and their artboards")
        t[2] = Tab(
            id: "history", title: "History", icon: "clock.arrow.circlepath",
            help: "Saved versions of the current thumbnail page — yours and the AI's.")
        return t
    }

    private var current: String { Self.tabs.contains { $0.id == doc.leftTab } ? doc.leftTab : "scenes" }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                tabBar(compact: false)
                tabBar(compact: true)
            }
            .padding(.horizontal, 7).frame(height: 44)
            Hairline()
            ZStack {
                page(current)
                    .id(current)
                    .transition(Motion.page(forward: forward))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .background(UI.panel)
    }

    @ViewBuilder private func page(_ id: String) -> some View {
        switch id {
        case "history": HistoryPanel(doc: doc)
        case "assets": AssetsPanel(doc: doc)
        default: WorkspaceList(doc: doc)
        }
    }

    private func tabBar(compact: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.id) { tab($0, compact: compact) }
            Spacer(minLength: 0)
        }
    }

    private func select(_ id: String) {
        ClickTrace.fired("sidebar tab \(id)")
        guard id != current else { return }
        let order = Self.tabs.map(\.id)
        forward = (order.firstIndex(of: id) ?? 0) > (order.firstIndex(of: current) ?? 0)
        DispatchQueue.main.async { withAnimation(Motion.snappy) { doc.leftTab = id } }
    }

    private func tab(_ t: Tab, compact: Bool) -> some View {
        let on = current == t.id
        return Button {
            select(t.id)
        } label: {
            HStack(spacing: 5) {
                if compact { Image(systemName: t.icon).font(.system(size: 11.5)) }
                if !compact || on {
                    Text(t.title).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1).fixedSize()
                }
            }
            .tabPill(
                selected: on, padding: 8, height: 26, cornerRadius: 6, gap: 1, hitHeight: nil,
                id: compact ? "tab-compact" : "tab", in: tabNS)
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
