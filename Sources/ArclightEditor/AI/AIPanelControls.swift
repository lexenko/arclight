import ArclightCore
import SwiftUI

struct ConnectMorePopover: View {
    @State private var popover = false
    var body: some View {
        SmallButton(title: "Connect another…", symbol: "plus", help: "Set up another AI agent") { popover.toggle() }
            .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
                ConnectGuide(projectPath: nil).padding(14).frame(width: 340)
            }
    }
}

struct AIStatusDot: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
            StatusDot(color: s.dotColor, pulsing: s.isBusy, size: 5.5)
                .help(s.text)
        }
    }
}

struct AIStatusText: View {
    let doc: EditorDocument
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
            Text(!Pref.agentsEnabled || (s.kind == .none && Pref.chatEnabled) ? "Chat" : s.text).font(UI.small)
                .foregroundStyle(s.kind == .none ? UI.dim : UI.label2)
                .lineLimit(1).truncationMode(.tail)
                .layoutPriority(-1)
        }
    }
}

struct AIPanelMoreMenu: View {
    private enum Page { case menu, notes, style }

    let doc: EditorDocument
    let floating: Bool
    let expanded: Bool
    let collapsed: Bool
    let toggleFloating: () -> Void
    let toggleExpanded: () -> Void
    let toggleCollapsed: () -> Void
    @State private var menuPopover = false
    @State private var page: Page = .menu
    @State private var notesText = ""
    @State private var hasNotes = false
    @State private var activeStyleName: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            IconButton(
                symbol: "ellipsis", help: "Pane options, project notes & visual style", active: menuPopover
            ) {
                hasNotes = ProjectNotes.read(doc.url) != nil
                activeStyleName = StyleLibrary.readProject(doc.url).map {
                    $0.name.isEmpty ? "Active" : $0.name
                }
                page = .menu
                menuPopover.toggle()
            }
            if hasNotes || activeStyleName != nil {
                Circle().fill(UI.accent).frame(width: 4.5, height: 4.5).offset(x: -3, y: 3)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            hasNotes = ProjectNotes.read(doc.url) != nil
            activeStyleName = StyleLibrary.readProject(doc.url).map { $0.name.isEmpty ? "Active" : $0.name }
        }
        .fastPopover(isPresented: $menuPopover, edge: .bottom, align: .trailing) {
            Group {
                if page == .notes {
                    ProjectNotesEditor(project: doc.url, text: $notesText, onSave: { hasNotes = $0 }) {
                        menuPopover = false
                    }
                } else if page == .style {
                    VisualStyleEditor(doc: doc, onSave: { activeStyleName = $0 }) {
                        menuPopover = false
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        PopoverMenuRow(
                            title: "Project notes…",
                            symbol: hasNotes ? "note.text" : "note.text.badge.plus",
                            trailing: hasNotes ? "Active" : nil
                        ) {
                            notesText = ProjectNotes.read(doc.url) ?? ""
                            page = .notes
                        }
                        PopoverMenuRow(
                            title: "Visual style…",
                            symbol: "paintpalette",
                            trailing: activeStyleName
                        ) {
                            page = .style
                        }
                        PopoverMenuDivider()
                        PopoverMenuRow(
                            title: floating ? "Dock beside inspector" : "Float over editor",
                            symbol: floating ? "sidebar.right" : "rectangle.inset.filled.and.person.filled"
                        ) {
                            menuPopover = false
                            toggleFloating()
                        }
                        if floating {
                            PopoverMenuRow(
                                title: expanded ? "Restore floating size" : "Expand full size",
                                symbol: expanded
                                    ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                            ) {
                                menuPopover = false
                                toggleExpanded()
                            }
                            PopoverMenuRow(
                                title: collapsed ? "Expand panel" : "Collapse to bar",
                                symbol: collapsed ? "chevron.down" : "chevron.up"
                            ) {
                                menuPopover = false
                                toggleCollapsed()
                            }
                        }
                        if Pref.chatEnabled {
                            PopoverMenuRow(
                                title: "Open chats window", symbol: "macwindow.on.rectangle", trailing: "⇧⌘A"
                            ) {
                                menuPopover = false
                                doc.openChatWindow()
                            }
                        }
                        PopoverMenuDivider()
                        PopoverMenuRow(title: "AI settings…", symbol: "gearshape") {
                            menuPopover = false
                            ChatSettingsLink.open()
                        }
                    }
                    .padding(6)
                    .frame(width: 224)
                }
            }
            .onDisappear { page = .menu }
        }
    }
}

struct AIStatusPill: View {
    let doc: EditorDocument
    var compact = false
    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference(Pref.aiPanel) private var open = false
    @Preference(Pref.aiFloat) private var layoutRaw = ""
    @Preference(Pref.aiFloating) private var floating = false
    @Preference private var seen: String
    @State private var hover = false

    init(doc: EditorDocument, compact: Bool = false) {
        self.doc = doc
        self.compact = compact
        _seen = Preference(wrappedValue: "", Pref.activitySeen(doc.url))
    }

    var body: some View {
        SwiftUI.TimelineView(SecondsWhile(on: !monitor.agents.isEmpty)) { ctx in
            let s = AIStatus.compute(for: doc, agents: Pref.agentsEnabled ? monitor.agents : [], now: ctx.date)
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
                        Text(!Pref.agentsEnabled || (s.kind == .none && Pref.chatEnabled) ? "Chat" : s.text).font(
                            UI.small
                        ).foregroundStyle(s.kind == .none ? UI.dim : UI.text).lineLimit(1)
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
                (Pref.agentsEnabled ? s.help : "Open or close chat")
                    + (unseen > 0 ? "\n\(unseen) new AI change\(unseen == 1 ? "" : "s") since you last looked." : "")
            )
            .fixedSize()
        }
        .background(
            GeometryReader { g in Color.clear.preference(key: AIPillFrameKey.self, value: g.frame(in: .global)) })
    }

    private var collapsed: Bool { floating && (AIPanelLayout.decode(layoutRaw)?.collapsed ?? false) }

    private var unseen: Int {
        guard Pref.agentsEnabled, !seen.isEmpty, doc.activity.contains(where: { $0.id == seen }) else { return 0 }
        return doc.activity.reversed().prefix { $0.id != seen }.filter(\.isAI).count
    }
}
