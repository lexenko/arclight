import AppKit
import ArclightCore
import SwiftUI

enum AIPanelState {

    static func toggle() {
        guard Pref.panelEnabled else { return }
        withMotion(Motion.snappy) {
            let doc = EditorWindowController.frontmost?.doc
            let opening = doc?.moment.isPresented == true || !isOpen
            doc?.hideMoment()
            PrefChanges.shared.write(Pref.aiPanel, opening)
        }
    }

    static var isOpen: Bool { Pref.panelEnabled && Pref.store.bool(forKey: Pref.aiPanel) }

    @discardableResult
    static func handleEscape(in w: NSWindow?) -> Bool {
        guard isOpen, Pref.store.bool(forKey: Pref.aiFloating), FloatingRegions.isFocused(w) else { return false }
        Pref.store.set(false, forKey: Pref.aiPanel)
        return true
    }
}

struct DockedAIPane: View {
    let doc: EditorDocument
    @Preference(Pref.aiFloating) private var floating = false

    var body: some View {
        AIPanelContent(
            doc: doc, floating: false, toggleFloating: { withMotion(Motion.snappy) { floating = true } },
            close: { withMotion(Motion.snappy) { Pref.store.set(false, forKey: Pref.aiPanel) } }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .floatingRegion()
    }
}

struct AIPanelContent: View {
    let doc: EditorDocument
    var floating: Bool = false
    var draggable: Bool = false
    var expanded: Bool = false
    var collapsed: Bool = false
    var toggleFloating: () -> Void = {}
    var toggleExpanded: () -> Void = {}
    var toggleCollapsed: () -> Void = {}
    var close: () -> Void = { Pref.store.set(false, forKey: Pref.aiPanel) }
    var onDragChanged: ((CGSize) -> Void)? = nil
    var onDragEnded: (() -> Void)? = nil

    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference private var seen: String
    @Preference(Pref.aiPanelTab) private var preferredTab = "chat"
    private var tab: String { Pref.chatEnabled ? (Pref.agentsEnabled ? preferredTab : "chat") : "activity" }
    @State private var dragPress = PressTracker()

    init(
        doc: EditorDocument, floating: Bool = false, draggable: Bool = false, expanded: Bool = false,
        collapsed: Bool = false, toggleFloating: @escaping () -> Void = {},
        toggleExpanded: @escaping () -> Void = {}, toggleCollapsed: @escaping () -> Void = {},
        close: @escaping () -> Void = { Pref.store.set(false, forKey: Pref.aiPanel) },
        onDragChanged: ((CGSize) -> Void)? = nil,
        onDragEnded: (() -> Void)? = nil
    ) {
        self.doc = doc
        self.floating = floating
        self.draggable = draggable
        self.expanded = expanded
        self.collapsed = collapsed
        self.toggleFloating = toggleFloating
        self.toggleExpanded = toggleExpanded
        self.toggleCollapsed = toggleCollapsed
        self.close = close
        self.onDragChanged = onDragChanged
        self.onDragEnded = onDragEnded
        _seen = Preference(wrappedValue: "", Pref.activitySeen(doc.url))
    }

    var body: some View {
        VStack(spacing: 0) {
            unifiedBar
            if !collapsed {
                Hairline()
                ZStack {
                    if Pref.chatEnabled {
                        ChatView(doc: doc, chat: doc.chat).id(doc.chat.id)
                            .environment(\.chatVisible, tab == "chat")
                            .opacity(tab == "chat" ? 1 : 0)
                            .offset(y: tab == "chat" || Motion.reduce ? 0 : 6)
                            .allowsHitTesting(tab == "chat")
                            .accessibilityHidden(tab != "chat")
                    }
                    if tab != "chat" {
                        VStack(spacing: 0) {
                            connection
                            Hairline()
                            ActivityPanel(doc: doc)
                        }
                        .transition(Motion.tabPage)
                    }
                }
                .clipped()
                .animation(Motion.tabs, value: tab)
            }
        }
        .frame(maxHeight: collapsed ? AIPanelLayout.headerHeight : .infinity, alignment: .top)
        .background(UI.panel)
        .onAppear { seen = doc.activity.last?.id ?? "" }
        .onChange(of: doc.activity.last?.id) { _, id in seen = id ?? "" }
    }

    private var unifiedBar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                if Pref.chatEnabled {
                    Button {
                        preferredTab = "chat"
                    } label: {
                        Text("Chat").font(.system(size: 11.5, weight: .medium))
                            .tabPill(
                                selected: tab == "chat", padding: 7, height: 22, gap: 1, hitHeight: 30)
                    }
                    .buttonStyle(.plain).cursor(.pointingHand).help("Chat with the AI")
                    .accessibilityAddTraits(tab == "chat" ? .isSelected : [])
                }
                if Pref.agentsEnabled {
                    Button {
                        preferredTab = "activity"
                    } label: {
                        HStack(spacing: 4) {
                            Text("Activity").font(.system(size: 11.5, weight: .medium))
                            if !monitor.agents.isEmpty {
                                AIStatusDot(doc: doc)
                            }
                        }
                        .tabPill(
                            selected: tab == "activity", padding: 7, height: 22, gap: 1, hitHeight: 30)
                    }
                    .buttonStyle(.plain).cursor(.pointingHand).help("Connected agents and live edits")
                    .accessibilityAddTraits(tab == "activity" ? .isSelected : [])
                }
            }
            .tabIndicator(for: tab, radius: 5)
            .fixedSize()
            if tab == "chat", !collapsed {
                ChatThreadButton(doc: doc, chats: doc.chats)
            } else {
                AIStatusText(doc: doc)
            }
            Spacer(minLength: 2)
            HStack(spacing: 2) {
                if tab == "chat", !collapsed {
                    ChatConnectionButton(chat: doc.chat)
                    ChatUsageButton(chat: doc.chat, chats: doc.chats, compact: true)
                    IconButton(symbol: "square.and.pencil", help: "New chat (⌘N)") {
                        doc.chats.newChat()
                    }
                    .disabled(doc.chat.transcript.items.isEmpty)
                }
                AIPanelMoreMenu(
                    doc: doc, floating: floating, expanded: expanded, collapsed: collapsed,
                    toggleFloating: toggleFloating, toggleExpanded: toggleExpanded, toggleCollapsed: toggleCollapsed
                )
                IconButton(symbol: "xmark", help: "Close AI pane (⌥⌘A)", action: close)
            }
            .fixedSize()
        }
        .padding(.leading, 8).padding(.trailing, 6)
        .frame(height: AIPanelLayout.headerHeight)
        .background {
            ZStack {
                UI.panel
                if draggable, let onDragChanged, let onDragEnded {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("aiFloatContainer"))
                                .onChanged { g in
                                    if !dragPress.isPressed { dragPress.begin() }
                                    if dragPress.update(g.translation) { onDragChanged(g.translation) }
                                }
                                .onEnded { _ in
                                    if dragPress.end() {
                                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { toggleExpanded() }
                                    } else {
                                        onDragEnded()
                                    }
                                }
                        )
                }
            }
        }
        .cursor(draggable ? .openHand : .arrow)
    }

    @ViewBuilder private var connection: some View {
        let agents = monitor.agents
        VStack(alignment: .leading, spacing: 8) {
            if agents.isEmpty {
                ConnectGuide(projectPath: doc.url.path)
                    .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    SmallCapsLabel(agents.count == 1 ? "Connected" : "Connected · \(agents.count)")
                        .contentTransition(.numericText())
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(agents) { a in AgentRow(agent: a, project: doc.url).transition(Motion.row) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: agents.count > 2 ? 260 : nil)
                    .fixedSize(horizontal: false, vertical: agents.count <= 2)
                    FlowLayout(spacing: 6) {
                        CopyButton(
                            title: "Copy project path", value: { doc.url.path }, symbol: "folder",
                            help: "Paste this path to your AI agent so it opens this project")
                        ConnectMorePopover()
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.animation(UI.snappy), value: agents.map(\.pid))
    }
}
