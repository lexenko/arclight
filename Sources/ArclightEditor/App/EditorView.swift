import AppKit
import ArclightCore
import SwiftUI

struct EditorView: View {
    let doc: EditorDocument
    @Preference(Pref.leftWidth) private var leftW: Double = 210
    @Preference(Pref.rightWidth) private var rightW: Double = 360
    @Preference(Pref.timelineHeight) private var timelineH: Double = 280
    @Preference(Pref.leftVisible) private var leftVisible = true
    @Preference(Pref.rightVisible) private var rightVisible = true
    @Preference(Pref.timelineVisible) private var timelineVisible = true
    @Preference(Pref.aiPanel) private var aiOpen = false
    @Preference(Pref.aiFloating) private var aiFloating = false
    @Preference(Pref.aiWidth) private var aiW: Double = 420
    @State private var liveChatWidth: Double?
    @State private var showExport = false
    @State private var showShortcuts = false
    @State private var showSoundClipPopover = false
    @State private var notes = NotePresenter()
    @State private var pill: CGRect = .zero

    var body: some View {
        Group {
            if let playback = doc.overview {
                ProjectPlayerView(doc: doc, playback: playback, export: { showExport = true })
            } else if doc.cinema {
                ViewportView(doc: doc)
            } else if doc.viewerOnly {
                VStack(spacing: 0) {
                    TopBar(doc: doc, export: { showExport = true })
                    Hairline()
                    ViewportView(doc: doc)
                        .overlay { FloatingAIPanel(doc: doc, pill: pill) }
                    if !doc.isThumbnail {
                        Hairline()
                        TransportBar(doc: doc).background(UI.panel)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    TopBar(doc: doc, export: { showExport = true })
                    Hairline()
                    GeometryReader { g in
                        panels(
                            PanelWidths.fit(
                                total: g.size.width,
                                left: leftVisible ? leftW : 0,
                                right: rightVisible ? rightW : 0,
                                ai: (Pref.panelEnabled && aiOpen && !aiFloating) ? (liveChatWidth ?? aiW) : 0))
                    }
                }
            }
        }
        .modifier(
            QuickNoteHost(presenter: notes) {
                if !aiOpen { doc.flash("Added to AI Chat draft · ⌥⌘A") }
            }
        ).ignoresSafeArea(.container, edges: .top)
        .onChange(of: Pref.chatEnabled) { _, enabled in
            if !enabled {
                doc.chatWindow?.close()
                doc.chatWindow = nil
                doc.existingChats?.disconnect()
            }
        }
        .onChange(of: Pref.panelEnabled) { _, enabled in if !enabled { aiOpen = false } }
        .onPreferenceChange(AIPillFrameKey.self) { pill = $0 }
        .background(UI.bg)
        .overlay(alignment: .top) {
            if let reason = doc.saveFailure ?? doc.reloadFailure {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(UI.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            doc.saveFailure == nil
                                ? "Couldn’t reload · showing the previous version"
                                : "Unsaved changes · your draft is still open"
                        )
                        .font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                        Text(reason).font(UI.small).foregroundStyle(UI.label2).lineLimit(2).help(reason)
                    }
                    Spacer()
                    Button("Retry") {
                        if doc.saveFailure != nil { doc.saveNow() } else { doc.poll() }
                    }.buttonStyle(PillButtonStyle(compact: true))
                    if doc.saveFailure != nil {
                        Button(doc.isThumbnail ? "Save a copy" : "Keep as Draft") { doc.saveDraftCopy() }.buttonStyle(
                            PillButtonStyle(primary: true, compact: true))
                    }
                }.padding(12).frame(maxWidth: 640).background(UI.panel, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(UI.warning.opacity(0.6))).shadow(radius: 8)
                    .padding(.top, 52)
            }
        }
        .themedRoot()
        .sheet(isPresented: $showExport) {
            if doc.isThumbnail {
                StillExportSheet(doc: doc, isPresented: $showExport).dismissOnOutsideClick($showExport)
            } else {
                ExportSheet(doc: doc, isPresented: $showExport).dismissOnOutsideClick($showExport)
            }
        }
        .sheet(isPresented: $showShortcuts) {
            ShortcutsSheet(isPresented: $showShortcuts, thumbnail: doc.isThumbnail)
                .dismissOnOutsideClick($showShortcuts)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showExport)) { n in
            if (n.object as? EditorDocument) === doc { showExport = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showShortcuts)) { n in
            if (n.object as? EditorDocument) === doc { showShortcuts = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showSoundStudioChat)) { n in
            if (n.object as? EditorDocument) === doc, Pref.panelEnabled {
                withMotion(Motion.snappy) { aiOpen = true }
            }
        }
    }

    private struct PanelAnimKey: Equatable {
        let left: Bool
        let right: Bool
        let timeline: Bool
        let ai: Bool
        let soundStudio: Bool
    }

    private func panels(_ w: PanelWidths) -> some View {
        let isSoundStudio = doc.soundStudio.active && !doc.isThumbnail && !doc.isEmptyWorkspace
        let showTimeline = !doc.isThumbnail && !doc.isEmptyWorkspace && (timelineVisible || isSoundStudio)
        let effectiveTimelineH = isSoundStudio ? max(timelineH, 290) : timelineH
        return HStack(spacing: 0) {
            if w.left > 0 {
                VStack(spacing: 0) {
                    VSplit(
                        collapsed: !doc.isThumbnail || doc.isEmptyWorkspace,
                        top: { LeftSidebar(doc: doc) },
                        bottom: {
                            if doc.isThumbnail && !doc.isEmptyWorkspace { ThumbnailLayersPanel(doc: doc) }
                        }
                    )
                    if Pref.panelEnabled {
                        Hairline()
                        AILauncher(doc: doc).padding(9).background(UI.panel)
                    }
                }
                .frame(width: w.left)
                .clipped()
                .transition(.move(edge: .leading).combined(with: .opacity))
                SideResizeHandle(width: $leftW, range: 160...420, growsRight: true, defaultWidth: 210)
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if doc.isThumbnail && !doc.isEmptyWorkspace {
                        ThumbnailToolBar(doc: doc).padding(.horizontal, 6).frame(maxHeight: .infinity).background(UI.bg)
                        Hairline(vertical: true)
                    }
                    ViewportView(doc: doc)
                        .overlay { if doc.isEmptyWorkspace { EmptyWorkspaceView(doc: doc) } }
                }
                if isSoundStudio && w.right == 0 {
                    Hairline()
                    SoundMixCompactTray(doc: doc) { showSoundClipPopover.toggle() }
                        .fastPopover(isPresented: $showSoundClipPopover, edge: .top, align: .trailing) {
                            InspectorView(doc: doc, soundOnly: true)
                                .frame(width: 340, height: 420)
                        }
                }
                if isSoundStudio {
                    Hairline()
                    SoundDirectionStrip(doc: doc)
                }
                if showTimeline { ResizeHandle(height: $timelineH) }
                if !doc.isEmptyWorkspace {
                    Parked(parked: !showTimeline) {
                        TimelineView(doc: doc, presentation: isSoundStudio ? .soundStudio : .motion)
                            .environment(\.notePresenter, notes)
                    }
                    .frame(height: showTimeline ? effectiveTimelineH : 0)
                    .opacity(showTimeline ? 1 : 0)
                    .allowsHitTesting(showTimeline)
                    .accessibilityHidden(!showTimeline)
                    .clipped()
                }
            }
            .frame(minWidth: PanelWidths.minCenter)
            .zIndex(1)
            if w.right > 0 {
                SideResizeHandle(width: $rightW, range: 300...640, growsRight: false, defaultWidth: 360)
                    .background(UI.panel).zIndex(11)
                Group {
                    if isSoundStudio {
                        SoundMixConsole(doc: doc)
                    } else {
                        InspectorView(doc: doc)
                    }
                }
                .frame(width: w.right).background(UI.panel)
                .clipped()
                .zIndex(2)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if w.ai > 0 {
                SideResizeHandle(
                    width: Binding(get: { liveChatWidth ?? w.ai }, set: { liveChatWidth = $0 }),
                    range: 320...w.aiMaximum, growsRight: false, defaultWidth: 420, fittedWidth: w.ai,
                    onEnd: {
                        if let liveChatWidth { aiW = liveChatWidth }
                        liveChatWidth = nil
                    }
                )
                .background(UI.panel).zIndex(12)
                DockedAIPane(doc: doc)
                    .frame(width: w.ai)
                    .clipped()
                    .zIndex(3)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(
            Motion.snappy,
            value: PanelAnimKey(
                left: leftVisible, right: rightVisible, timeline: timelineVisible, ai: aiOpen && !aiFloating,
                soundStudio: isSoundStudio)
        )
        .overlay {
            if aiFloating || w.autoFloat { FloatingAIPanel(doc: doc, pill: pill) }
        }
        .overlay {
            if let ws = doc.switching { WorkspaceCurtain(workspace: ws).transition(.opacity) }
        }
        .clipped()
    }
}

struct PanelWidths: Equatable {
    var left: Double, right: Double, ai: Double = 0
    var aiMaximum: Double = 720
    var autoFloat = false

    static let minCenter: Double = 440
    static let handle: Double = 7
    static let mins = (left: 160.0, right: 300.0, ai: 320.0)

    static func fit(total: Double, left: Double, right: Double, ai: Double = 0) -> PanelWidths {
        var w = PanelWidths(left: left, right: right, ai: ai)
        let handles = (left > 0 ? handle : 0) + (right > 0 ? handle : 0) + (ai > 0 ? handle : 0)
        if ai > 0 {
            let reserved = minCenter + handles + (left > 0 ? mins.left : 0) + (right > 0 ? mins.right : 0)
            if total < reserved + mins.ai {
                var fallback = fit(total: total, left: left, right: right)
                fallback.autoFloat = true
                return fallback
            }
            w.aiMaximum = max(mins.ai, min(720, total - reserved))
        }
        var over = w.left + w.right + w.ai + minCenter + handles - total
        func take(_ v: inout Double, _ min: Double) {
            guard over > 0, v > min else { return }
            let d = Swift.min(over, v - min)
            v -= d; over -= d
        }
        if w.left > 0 { take(&w.left, mins.left) }
        if w.right > 0 { take(&w.right, mins.right) }
        if w.ai > 0 { take(&w.ai, mins.ai) }
        return w
    }
}

struct EmptyWorkspaceView: View {
    let doc: EditorDocument

    private var detail: String {
        if doc.isThumbnail { return "Create a thumbnail using the project’s style and assets." }
        if !doc.store.draftScenes.isEmpty { return "Creating a new scene will leave your drafts unchanged." }
        return "Create a scene to start working on motion graphics."
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: doc.isThumbnail ? "photo.on.rectangle.angled" : "film")
                .font(.system(size: 30, weight: .light)).foregroundStyle(UI.dim)
            Text(doc.isThumbnail ? "No thumbnails yet" : "No active scenes")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
            Text(detail).font(UI.font).foregroundStyle(UI.dim).multilineTextAlignment(.center).frame(maxWidth: 340)
            Button(doc.isThumbnail ? "Create Thumbnail" : "Create Scene") {
                if doc.isThumbnail { doc.newThumbnail() } else { doc.newScene() }
            }
            .buttonStyle(PillButtonStyle(primary: true))
            if !doc.isThumbnail {
                ForEach(doc.recoveryDrafts, id: \.id) { draft in
                    Button("Open recovery draft “\(draft.name ?? draft.id)”") { doc.open(scene: draft.id) }
                        .buttonStyle(PillButtonStyle())
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UI.bg)
    }
}

struct VSplit<Top: View, Bottom: View>: View {
    var collapsed = false
    @ViewBuilder let top: () -> Top
    @ViewBuilder let bottom: () -> Bottom
    @Preference(Pref.thumbnailLayersSplit) private var fraction: Double = 0.42
    @State private var startFraction: Double?

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let topH = collapsed ? h : min(max(h * fraction, 120), h - 140)
            VStack(spacing: 0) {
                top().frame(width: g.size.width, height: topH).clipped()
                if !collapsed {
                    Rectangle().fill(UI.border).frame(height: 1)
                        .overlay(
                            Color.clear.frame(height: 7).contentShape(Rectangle()).cursor(.resizeUpDown)
                                .gesture(
                                    DragGesture()
                                        .onChanged { v in
                                            if startFraction == nil { startFraction = fraction }
                                            fraction = min(
                                                max(
                                                    (startFraction ?? fraction) + v.translation.height / max(h, 1), 0.15
                                                ), 0.85)
                                        }
                                        .onEnded { _ in startFraction = nil }))
                    bottom().frame(width: g.size.width).frame(maxHeight: .infinity).clipped()
                }
            }
        }
        .clipped()
    }
}

private struct WorkspaceCurtain: View {
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: workspace.symbol).font(.system(size: 22, weight: .light)).foregroundStyle(UI.dim)
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(workspace.title).font(UI.font).foregroundStyle(UI.label2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UI.bg)
        .contentShape(Rectangle())
    }
}
