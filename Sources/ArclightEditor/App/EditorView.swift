import AppKit
import ArclightCore
import SwiftUI

struct EditorView: View {
    let doc: EditorDocument
    @Preference(Pref.leftWidth) private var leftW: Double = 232
    @Preference(Pref.rightWidth) private var rightW: Double = 340
    @Preference(Pref.timelineHeight) private var timelineH: Double = 298
    @Preference(Pref.leftVisible) private var leftVisible = true
    @Preference(Pref.rightVisible) private var rightVisible = true
    @Preference(Pref.timelineVisible) private var timelineVisible = true
    @Preference(Pref.aiPanel) private var aiOpen = false
    @Preference(Pref.aiFloating) private var aiFloating = false
    @Preference(Pref.aiWidth) private var aiW: Double = 390
    @State private var liveChatWidth: Double?
    @State private var showExport = false
    @State private var showShortcuts = false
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
                        let docked = doc.moment.isPresented || (Pref.panelEnabled && aiOpen && !aiFloating)
                        let layout = SoundWorkspaceLayout(
                            size: g.size, browser: leftVisible ? leftW : 0, inspector: rightVisible ? rightW : 0,
                            timeline: doc.soundStudio.active && doc.soundStudio.tallTimeline
                                ? g.size.height : timelineH, dock: docked ? liveChatWidth ?? aiW : 0)
                        panels(layout)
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
                doc.moment.cancel()
                doc.chatWindow?.close()
                doc.chatWindow = nil
                doc.existingChats?.disconnect()
            }
        }
        .onChange(of: Pref.panelEnabled) { _, enabled in if !enabled { aiOpen = false } }
        .onChange(of: doc.viewerOnly || doc.cinema || doc.overview != nil) { _, away in
            if away { doc.hideMoment() }
        }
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
                withMotion(Motion.snappy) {
                    if Pref.chatEnabled { PrefChanges.shared.write(Pref.aiPanelTab, "chat") }
                    doc.hideMoment(); aiOpen = true
                }
            }
        }
    }

    private struct PanelAnimKey: Equatable {
        let left: Bool
        let right: Bool
        let timeline: Bool
        let ai: Bool
    }

    private var studio: Bool { doc.soundStudio.active && !doc.isThumbnail && !doc.isEmptyWorkspace }

    /// Keep the Metal canvas, its pan/zoom state, transport and time axis mounted.
    /// Only the contents of the browser, inspector and tracks belong to a mode.
    private func panels(_ w: SoundWorkspaceLayout) -> some View {
        let showTimeline = !doc.isThumbnail && !doc.isEmptyWorkspace && timelineVisible
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if w.browser > 0 {
                        TabPage(selection: studio) {
                            if studio {
                                StudioBrowser(doc: doc)
                            } else {
                                VSplit(
                                    collapsed: !doc.isThumbnail || doc.isEmptyWorkspace,
                                    top: { LeftSidebar(doc: doc) },
                                    bottom: {
                                        if doc.isThumbnail && !doc.isEmptyWorkspace { ThumbnailLayersPanel(doc: doc) }
                                    })
                            }
                        }
                        .frame(width: w.browser).background(UI.panel)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                        SideResizeHandle(
                            width: $leftW, range: SoundWorkspaceLayout.minimumBrowser...420,
                            growsRight: true, defaultWidth: 232, fittedWidth: w.browser)
                    }
                    if doc.isThumbnail && !doc.isEmptyWorkspace {
                        ThumbnailToolBar(doc: doc).padding(.horizontal, 6).frame(maxHeight: .infinity).background(UI.bg)
                        Hairline(vertical: true)
                    }
                    ViewportView(doc: doc)
                        .overlay { if doc.isEmptyWorkspace { EmptyWorkspaceView(doc: doc) } }
                }
                .frame(maxHeight: .infinity)
                .clipped()
                if showTimeline {
                    ResizeHandle(
                        height: Binding(
                            get: { w.timeline },
                            set: {
                                doc.soundStudio.tallTimeline = false; timelineH = $0
                            }))
                }
                if !doc.isEmptyWorkspace {
                    Parked(parked: !showTimeline) {
                        TimelineView(doc: doc)
                            .environment(\.notePresenter, notes)
                    }
                    .frame(height: showTimeline ? w.timeline : 0)
                    .opacity(showTimeline ? 1 : 0)
                    .allowsHitTesting(showTimeline)
                    .accessibilityHidden(!showTimeline)
                    .clipped()
                }
            }
            .frame(minWidth: PanelWidths.minCenter)
            .zIndex(1)
            if w.inspector > 0 {
                SideResizeHandle(
                    width: $rightW, range: 300...640, growsRight: false, defaultWidth: 340, fittedWidth: w.inspector
                )
                .background(UI.panel).zIndex(11)
                TabPage(selection: studio) {
                    if studio {
                        SoundMixConsole(doc: doc)
                    } else if doc.isEmptyWorkspace {
                        Text(doc.isThumbnail ? "No artboard selected" : "No scene selected")
                            .font(UI.font).foregroundStyle(UI.dim)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        InspectorView(doc: doc)
                    }
                }
                .frame(width: w.inspector).background(UI.panel)
                .zIndex(2)
                .transition(.opacity)
            }
            if w.dock > 0 {
                SideResizeHandle(
                    width: Binding(get: { liveChatWidth ?? w.dock }, set: { liveChatWidth = $0 }),
                    range: 340...w.dockMaximum, growsRight: false, defaultWidth: 390, fittedWidth: w.dock,
                    onEnd: {
                        if let liveChatWidth { aiW = liveChatWidth }
                        liveChatWidth = nil
                    }
                )
                .background(UI.panel).zIndex(12)
                TabPage(selection: doc.moment.isPresented) {
                    if doc.moment.isPresented {
                        MomentPanel(doc: doc, session: doc.moment)
                    } else {
                        DockedAIPane(doc: doc)
                    }
                }
                .frame(width: w.dock)
                .clipped()
                .zIndex(3)
                .transition(.opacity)
            }
        }
        .animation(
            Motion.animation(UI.snappy),
            value: PanelAnimKey(
                left: leftVisible, right: rightVisible, timeline: timelineVisible, ai: w.dock > 0)
        )
        .overlay {
            if !doc.moment.isPresented && (aiFloating || w.autoFloat) { FloatingAIPanel(doc: doc, pill: pill) }
        }
        .overlay {
            UI.bg.opacity(doc.switching == nil ? 0 : 0.88)
                .allowsHitTesting(doc.switching != nil)
                .accessibilityHidden(true)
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

    static func fit(
        total: Double, left: Double, right: Double, ai: Double = 0, minimumCenter: Double = minCenter
    ) -> PanelWidths {
        var w = PanelWidths(left: left, right: right, ai: ai)
        let handles = (left > 0 ? handle : 0) + (right > 0 ? handle : 0) + (ai > 0 ? handle : 0)
        if ai > 0 {
            let reserved = minimumCenter + handles + (left > 0 ? mins.left : 0) + (right > 0 ? mins.right : 0)
            if total < reserved + mins.ai {
                var fallback = fit(total: total, left: left, right: right, minimumCenter: minimumCenter)
                fallback.autoFloat = true
                return fallback
            }
            w.aiMaximum = max(mins.ai, min(720, total - reserved))
        }
        var over = w.left + w.right + w.ai + minimumCenter + handles - total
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
