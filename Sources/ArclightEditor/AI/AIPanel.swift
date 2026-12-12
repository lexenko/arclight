import AppKit
import ArclightCore
import SwiftUI

/// Open/closed state of the floating AI panel (shared by all windows, remembered between launches).
/// Position, size and collapsed state live in `AIPanelLayout`.
enum AIPanelState {

    static func toggle() {
        withMotion(Motion.snappy) {
            Pref.store.set(!Pref.store.bool(forKey: Pref.aiPanel), forKey: Pref.aiPanel)
        }
    }

    static var isOpen: Bool { Pref.store.bool(forKey: Pref.aiPanel) }

    /// Esc in an editor window: closes the AI panel only when floating if the last click landed inside it.
    /// Text fields handle Esc before this.
    @discardableResult
    static func handleEscape(in w: NSWindow?) -> Bool {
        guard isOpen, Pref.store.bool(forKey: Pref.aiFloating), FloatingRegions.isFocused(w) else { return false }
        Pref.store.set(false, forKey: Pref.aiPanel)
        return true
    }
}

/// Docked right-hand AI workspace pane: integrates cleanly alongside the inspector without floating over the canvas,
/// and registers its frame with `FloatingRegions` so `⌘C`/`⌘A`/`⌘N`/`⌃Tab` route directly to the AI chat.
struct DockedAIPane: View {
    let doc: EditorDocument
    @Preference(Pref.aiFloating) private var floating = false
    @State private var window: NSWindow?
    @State private var region: CGRect?

    var body: some View {
        AIPanelContent(doc: doc, floating: false, toggleFloating: { withMotion(Motion.snappy) { floating = true } },
            close: { withMotion(Motion.snappy) { Pref.store.set(false, forKey: Pref.aiPanel) } })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                GeometryReader { g in
                    let r = g.frame(in: .global)
                    Color.clear
                        .onChange(of: r, initial: true) { _, next in
                            region = next.isNull ? nil : next
                            if let window { FloatingRegions.set(region, for: window) }
                        }
                }
            )
            .background(
                WindowObserver { w in
                    if let old = window, old !== w { FloatingRegions.set(nil, for: old) }
                    window = w
                    if let w { FloatingRegions.set(region, for: w) }
                }
            )
            .onAppear { FloatingRegions.installFocusTracking() }
            .onDisappear { if let window { FloatingRegions.set(nil, for: window) } }
    }
}

/// The AI panel's body with ONE unified 38pt bar (Chat/Activity switch, thread switcher, usage, and pane controls)
/// instead of stacked toolbars. Used by both `DockedAIPane` and `FloatingAIPanel`.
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
    @Preference(Pref.aiPanelTab) private var tab = "chat"
    @Namespace private var tabNS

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
                    // The chat stays built while Activity is shown (it doesn't follow the document, so it costs nothing
                    // there): coming back is instant instead of laying out a long transcript again.
                    ChatView(doc: doc, chat: doc.chat).id(doc.chat.id)
                        .environment(\.chatVisible, tab == "chat")
                        .opacity(tab == "chat" ? 1 : 0)
                        .allowsHitTesting(tab == "chat")
                        .accessibilityHidden(tab != "chat")
                    if tab != "chat" {
                        VStack(spacing: 0) {
                            connection
                            Hairline()
                            ActivityPanel(doc: doc)
                        }
                    }
                }
                .clipped()
            }
        }
        .frame(maxHeight: collapsed ? AIPanelLayout.headerHeight : .infinity, alignment: .top)
        .background(UI.panel)
        // The chat shows its own changes as they happen, so both tabs count as having seen the feed.
        .onAppear { seen = doc.activity.last?.id ?? "" }
        .onChange(of: doc.activity.last?.id) { _, id in seen = id ?? "" }
    }

    private var unifiedBar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                Button {
                    withMotion(Motion.snappy) { tab = "chat" }
                } label: {
                    Text("Chat").font(.system(size: 11.5, weight: tab == "chat" ? .semibold : .regular))
                        .tabPill(
                            selected: tab == "chat", padding: 7, height: 22, cornerRadius: 5, gap: 1, hitHeight: 30,
                            id: "aitab", in: tabNS)
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Chat with the AI")
                Button {
                    withMotion(Motion.snappy) { tab = "activity" }
                } label: {
                    HStack(spacing: 4) {
                        Text("Activity").font(.system(size: 11.5, weight: tab == "activity" ? .semibold : .regular))
                        if !monitor.agents.isEmpty {
                            AIStatusDot(doc: doc)
                        }
                    }
                    .tabPill(
                        selected: tab == "activity", padding: 7, height: 22, cornerRadius: 5, gap: 1, hitHeight: 30,
                        id: "aitab", in: tabNS)
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Connected agents and live edits")
            }
            .fixedSize()
            if tab == "chat", !collapsed {
                ChatThreadButton(doc: doc, chats: doc.chats)
            } else {
                AIStatusText(doc: doc)
            }
            Spacer(minLength: 2)
            HStack(spacing: 2) {
                if tab == "chat", !collapsed {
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
                            DragGesture(minimumDistance: 3, coordinateSpace: .named("aiFloatContainer"))
                                .onChanged { onDragChanged($0.translation) }
                                .onEnded { _ in onDragEnded() }
                        )
                        .onTapGesture(count: 2) { toggleExpanded() }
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

/// "Connect another…" — the setup steps in a popover, for when one agent is already connected.
private struct ConnectMorePopover: View {
    @State private var popover = PopoverToggle()
    var body: some View {
        SmallButton(title: "Connect another…", symbol: "plus", help: "Set up another AI agent") { popover.toggle() }
            .fastPopover(isPresented: $popover.presented, edge: .bottom, align: .leading) {
                ConnectGuide(projectPath: nil).padding(14).frame(width: 300)
            }
    }
}

/// Isolated timeline dot so 1-second agent status ticks never rebuild the surrounding header buttons or cancel tooltips.
private struct AIStatusDot: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: monitor.agents, now: ctx.date)
            StatusDot(color: s.dotColor, pulsing: s.isBusy, size: 5.5)
                .help(s.text)
        }
    }
}

private struct AIStatusText: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: monitor.agents, now: ctx.date)
            Text(s.text).font(UI.small).foregroundStyle(s.kind == .none ? UI.dim : UI.label2)
                .lineLimit(1).truncationMode(.tail)
                .layoutPriority(-1)
        }
    }
}

/// Overflow menu in the unified AI header: consolidates secondary pane actions and project notes into one crisp popover
/// so narrow panes never overflow or crush tab labels.
private struct AIPanelMoreMenu: View {
    let doc: EditorDocument
    let floating: Bool
    let expanded: Bool
    let collapsed: Bool
    let toggleFloating: () -> Void
    let toggleExpanded: () -> Void
    let toggleCollapsed: () -> Void
    @State private var menuPopover = PopoverToggle()
    @State private var notesOpen = false
    @State private var notesText = ""
    @State private var hasNotes = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            IconButton(symbol: "ellipsis", help: "Pane options & project notes", active: menuPopover.isPresented || notesOpen) {
                menuPopover.toggle()
            }
            if hasNotes {
                Circle().fill(UI.accent).frame(width: 4.5, height: 4.5).offset(x: -3, y: 3)
                    .allowsHitTesting(false)
            }
            Color.clear.frame(width: 1, height: 1)
                .fastPopover(isPresented: $notesOpen, edge: .bottom, align: .trailing) {
                    ProjectNotesEditor(project: doc.chat.project, text: $notesText) {
                        notesOpen = false
                    }
                    .onDisappear {
                        try? ProjectNotes.write(notesText, project: doc.chat.project)
                        hasNotes = ProjectNotes.read(doc.chat.project) != nil
                    }
                }
        }
        .onAppear { hasNotes = ProjectNotes.read(doc.chat.project) != nil }
        .fastPopover(isPresented: $menuPopover.presented, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                MenuActionRow(
                    symbol: hasNotes ? "note.text" : "note.text.badge.plus",
                    title: "Project notes…",
                    trailing: hasNotes ? "Active" : nil
                ) {
                    menuPopover.dismiss()
                    notesText = ProjectNotes.read(doc.chat.project) ?? ""
                    DispatchQueue.main.async { notesOpen = true }
                }
                Hairline().padding(.vertical, 3)
                MenuActionRow(
                    symbol: floating ? "sidebar.right" : "rectangle.inset.filled.and.person.filled",
                    title: floating ? "Dock beside inspector" : "Float over editor"
                ) {
                    menuPopover.dismiss()
                    toggleFloating()
                }
                if floating {
                    MenuActionRow(
                        symbol: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        title: expanded ? "Restore floating size" : "Expand full size"
                    ) {
                        menuPopover.dismiss()
                        toggleExpanded()
                    }
                    MenuActionRow(
                        symbol: collapsed ? "chevron.down" : "chevron.up",
                        title: collapsed ? "Expand panel" : "Collapse to bar"
                    ) {
                        menuPopover.dismiss()
                        toggleCollapsed()
                    }
                }
                MenuActionRow(symbol: "macwindow.on.rectangle", title: "Open chats window", trailing: "⇧⌘A") {
                    menuPopover.dismiss()
                    doc.openChatWindow()
                }
                Hairline().padding(.vertical, 3)
                MenuActionRow(symbol: "gearshape", title: "AI settings…") {
                    menuPopover.dismiss()
                    ChatSettingsLink.open()
                }
            }
            .padding(6)
            .frame(width: 224)
            .background(UI.panel)
        }
    }
}

private struct MenuActionRow: View {
    let symbol: String
    let title: String
    var trailing: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(UI.label2)
                    .frame(width: 14)
                Text(title).font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing).font(.system(size: 10, design: .monospaced)).foregroundStyle(UI.faint)
                }
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover ? UI.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

/// Top-bar pill: is an AI agent connected, and is it reading or editing this project right now?
/// Click toggles the AI panel. `compact` shows only the icon and dot.
struct AIStatusPill: View {
    let doc: EditorDocument
    var compact = false
    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference(Pref.aiPanel) private var open = false
    @Preference(Pref.aiFloat) private var layoutRaw = ""
    @Preference private var seen: String
    @State private var hover = false

    init(doc: EditorDocument, compact: Bool = false) {
        self.doc = doc
        self.compact = compact
        _seen = Preference(wrappedValue: "", Pref.activitySeen(doc.url))
    }

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: monitor.agents, now: ctx.date)
            let busy = s.isBusy
            let badge = unseen > 0 && (!open || collapsed)
            Button {
                withMotion(Motion.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(busy || open ? UI.ai : UI.label2)
                    StatusDot(color: s.dotColor, pulsing: busy)
                    if !compact {
                        Text(s.text).font(UI.small).foregroundStyle(s.kind == .none ? UI.dim : UI.text).lineLimit(1)
                            .id(s.text).transition(.opacity)
                    }
                    if badge {
                        Text("\(min(unseen, 99))").font(.system(size: 9.5, weight: .bold)).foregroundStyle(UI.onAccent)
                            .padding(.horizontal, 5).frame(height: 15).background(Capsule().fill(UI.accent))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(open ? UI.selected : hover ? UI.hover : UI.raised))
                .overlay(Capsule().stroke(busy ? UI.ai.opacity(0.6) : UI.border))
                .barHit()
                .animation(UI.fade, value: s)
                .animation(UI.fade, value: unseen)
            }
            .buttonStyle(.plain).onHover { hover = $0 }.cursor(.pointingHand)
            .help(
                s.help + (unseen > 0 ? "\n\(unseen) new AI change\(unseen == 1 ? "" : "s") since you last looked." : "")
            )
            .fixedSize()
        }
        // The floating panel opens out of the pill.
        .background(
            GeometryReader { g in Color.clear.preference(key: AIPillFrameKey.self, value: g.frame(in: .global)) })
    }

    /// The panel is open but shows only its header (its feed isn't visible, so new changes still count as unseen).
    private var collapsed: Bool { AIPanelLayout.decode(layoutRaw)?.collapsed ?? false }

    /// AI calls logged since the panel's feed was last visible (0 until the panel has been opened once for this project).
    private var unseen: Int {
        guard !seen.isEmpty, doc.activity.contains(where: { $0.id == seen }) else { return 0 }
        return doc.activity.reversed().prefix { $0.id != seen }.filter(\.isAI).count
    }
}
