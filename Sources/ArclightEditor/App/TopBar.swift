import AppKit
import ArclightCore
import SwiftUI

struct TopBar: View {
    let doc: EditorDocument
    let export: () -> Void
    @Preference(Pref.thumbnails) private var thumbnails = false
    @State private var renamingProject = false
    @State private var leading: CGFloat = TopBar.defaultLeading
    @State private var height: CGFloat = TopBar.defaultHeight
    private static let defaultHeight: CGFloat = 46
    private static let defaultLeading: CGFloat = 76
    private static let compactLeading: CGFloat = 12

    private enum Density: Int, Comparable {
        case compact, medium, full
        static func < (a: Density, b: Density) -> Bool { a.rawValue < b.rawValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let density: Density = width >= 1400 ? .full : width >= 1220 ? .medium : .compact
            controls(width: width, density: density)
        }
        .frame(height: height)
        .background(
            WindowObserver { w in
                leading = TopBar.leading(for: w); height = TopBar.height(for: w)
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: .renameProject)) { n in
            if (n.object as? EditorDocument) === doc { renamingProject = true }
        }
    }

    private func controls(width: CGFloat, density: Density) -> some View {
        TopBarLayout {
            HStack(spacing: 8) {
                HomeLogoButton()
                if let preview = ArclightVersion.preview {
                    Text("PREVIEW").font(UI.monoSmall).foregroundStyle(UI.accent)
                        .fixedSize().help(preview).accessibilityLabel("Preview build \(preview)")
                }
                InlineRename(
                    text: doc.project.name, placeholder: "Project name", bold: true, editing: $renamingProject,
                    help: "Project — click to rename"
                ) { n in
                    doc.renameProject(n)
                    let own = NSApp.windows.first { ($0.windowController as? EditorWindowController)?.doc === doc }
                    own?.title = doc.project.name
                }
                .layoutPriority(1)
                if !doc.isEmptyWorkspace, density != .compact || !thumbnails {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(UI.faint).accessibilityHidden(true)
                    SceneNameRename(doc: doc)
                }
            }
            .padding(.leading, leading)
            HStack(spacing: 0) {
                if doc.canOpenSoundStudio || thumbnails || doc.isThumbnail {
                    WorkspaceSwitch(doc: doc, thumbnails: thumbnails || doc.isThumbnail, compact: density == .compact)
                }
            }
            right(width: width, density: density).padding(.trailing, 12)
        }
        .frame(height: height)
        .environment(\.barHitHeight, height)
        .background(WindowDragArea())
        .background(UI.bg)
    }

    private func right(width: CGFloat, density: Density) -> some View {
        HStack(spacing: 8) {
            ProblemsButton(doc: doc)
            if let b = doc.busy {
                let exporting = doc.exportJob.running
                Button {
                    if exporting { export() }
                } label: {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                        if density == .full {
                            Text(b).font(UI.small).foregroundStyle(UI.dim).lineLimit(1).frame(maxWidth: 120)
                        }
                    }
                    .padding(.horizontal, exporting ? 6 : 0).frame(height: 22)
                    .background(Capsule().fill(exporting ? UI.raised : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).cursor(exporting ? .pointingHand : .arrow)
                .help(exporting ? "\(b) — click to show the export" : b)
            }
            if let language = doc.project.language {
                Button {
                    (NSApp.delegate as? AppDelegate)?.showSettings(tab: "Project")
                } label: {
                    Label(language, systemImage: "globe").lineLimit(1).frame(maxWidth: 94)
                }.buttonStyle(PillButtonStyle(compact: true)).help("Preview and export language · " + language)
            }
            if !doc.isThumbnail {
                CanvasMenu(doc: doc, showFPS: density > .compact)
            }
            EditorOptions(doc: doc)
            if Pref.panelEnabled {
                AILauncher(doc: doc, compact: width < 1180 && thumbnails)
            }
            Button(action: export) {
                if doc.exportJob.outdated != nil && !doc.isThumbnail {
                    Label("Export", systemImage: "clock.badge.exclamationmark")
                } else {
                    Text("Export")
                }
            }.buttonStyle(PillButtonStyle(primary: true))
                .help(
                    doc.isThumbnail
                        ? "Export thumbnails (⌘E)"
                        : doc.exportJob.outdated.map { "\($0) predates project changes. Export an updated copy (⌘E)." }
                            ?? "Export video (⌘E)"
                )
                .onChange(of: doc.scene.id, initial: true) { _, _ in doc.refreshExportStatus() }
                .disabled(doc.isEmptyWorkspace)
        }
    }

    static func leading(for w: NSWindow?) -> CGFloat {
        guard let w else { return defaultLeading }
        if w.styleMask.contains(.fullScreen) { return compactLeading }
        if !w.styleMask.contains(.titled) { return defaultLeading }
        guard let zoom = w.standardWindowButton(.zoomButton), !zoom.isHidden, zoom.alphaValue > 0.01,
            zoom.window === w, zoom.superview?.isHidden == false
        else { return compactLeading }
        return ceil(zoom.convert(zoom.bounds, to: nil).maxX) + 10
    }

    static func height(for w: NSWindow?) -> CGFloat {
        guard let w, w.styleMask.contains(.titled), !w.styleMask.contains(.fullScreen) else { return defaultHeight }
        let titlebar = w.frame.height - w.contentLayoutRect.height
        return titlebar >= 28 ? max(38, titlebar.rounded()) : defaultHeight
    }
}

/// Changing the scene name, hiding canvas tools in Thumbnails, or refreshing
/// a status icon must not move the tab under the pointer. Give the title the
/// remaining space and shift the tabs only if the trailing tools require it.
private struct TopBarLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let natural = ProposedViewSize(width: nil, height: bounds.height)
        let trailing = bounds.maxX - subviews[2].sizeThatFits(natural).width
        let tabs = subviews[1].sizeThatFits(natural).width
        let ideal = bounds.midX - tabs / 2
        let start = tabs > 0 ? min(ideal, trailing - 12 - tabs).rounded() : trailing
        let title = ProposedViewSize(width: max(0, start - bounds.minX - 12), height: bounds.height)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: title)
        subviews[1].place(at: CGPoint(x: start, y: bounds.midY), anchor: .leading, proposal: natural)
        subviews[2].place(at: CGPoint(x: trailing, y: bounds.midY), anchor: .leading, proposal: natural)
    }
}

private struct SceneNameRename: View {
    let doc: EditorDocument
    @State private var editing = false
    var body: some View {
        InlineRename(
            text: doc.scene.name ?? doc.target.artboardId ?? doc.scene.id,
            placeholder: doc.isThumbnail ? "Artboard name" : "Scene name", bold: false, editing: $editing,
            help: doc.isThumbnail ? "Current artboard — click to rename" : "Current scene — click to rename"
        ) { n in
            if case .artboard(let p, let a) = doc.target {
                doc.renameArtboard(a, in: p, n)
            } else {
                doc.renameScene(doc.scene.id, n)
            }
        }
    }
}

private struct CanvasMenu: View {
    let doc: EditorDocument
    var showFPS = true
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        let w = Int(doc.canvasSize.width), h = Int(doc.canvasSize.height)
        Button {
            popover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: w >= h ? "rectangle" : "rectangle.portrait").font(.system(size: 10))
                Text("\(w)×\(h)" + (showFPS ? " · \(fmt(doc.fps)) fps" : "")).font(UI.monoSmall).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8))
            }
            .foregroundStyle(hover || popover ? UI.text : UI.dim)
            .padding(.horizontal, 6).frame(height: 26)
            .background(hover || popover ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize().cursor(.pointingHand)
        .onHover { hover = $0 }
        .help("Canvas size and frame rate: \(w)×\(h) at \(fmt(doc.fps)) fps")
        .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuSection("Canvas — whole project")
                ForEach(EditorDocument.presets, id: \.self) { p in
                    let on = p.w == doc.project.size.first && p.h == doc.project.size.last
                    PopoverMenuRow(
                        title: "\(p.title) · \(p.subtitle)",
                        trailing: "\(p.w)×\(p.h)",
                        checked: on
                    ) {
                        doc.setProjectCanvas(width: p.w, height: p.h)
                        popover = false
                    }
                }
                PopoverMenuDivider()
                PopoverMenuSection("Frame rate")
                FlowLayout(spacing: 4) {
                    ForEach(EditorDocument.frameRates, id: \.self) { f in
                        let on = abs(doc.project.fps - f) < 0.001
                        Button {
                            doc.setProjectFPS(f)
                        } label: {
                            Text("\(fmt(f)) fps").font(UI.monoSmall).lineLimit(1)
                                .outlinedChip(hover: false, on: on, padding: 8, height: 22, cornerRadius: 5)
                        }
                        .buttonStyle(.plain).cursor(.pointingHand)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                PopoverMenuDivider()
                PopoverMenuRow(title: "Custom size, per-scene overrides…", symbol: "slider.horizontal.3") {
                    popover = false
                    (NSApp.delegate as? AppDelegate)?.showSettings(nil)
                }
            }
            .padding(6)
            .frame(width: 340)
        }
    }
}

private struct EditorOptions: View {
    @State private var open = false
    @State private var showScript = false
    let doc: EditorDocument
    @Preference(Pref.leftVisible) private var leftVisible = true
    @Preference(Pref.timelineVisible) private var timelineVisible = true
    @Preference(Pref.rightVisible) private var rightVisible = true
    @Preference(Pref.aiPanel) private var chat = false
    @Preference(Pref.aiFloating) private var floating = false

    private var inspectorShown: Bool {
        !doc.moment.isPresented && rightVisible && !(Pref.panelEnabled && chat && !floating)
    }

    var body: some View {
        IconButton(symbol: "ellipsis.circle", help: "Editor options, panels and settings", active: open) {
            open.toggle()
        }
        .accessibilityLabel("Editor options")
        .fastPopover(isPresented: $open, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                if Pref.scriptEnabled {
                    PopoverMenuRow(title: "Project script…", symbol: "doc.text") {
                        open = false
                        showScript = true
                    }
                    PopoverMenuDivider()
                }
                if !doc.viewerOnly {
                    PopoverMenuRow(
                        title: leftVisible ? "Hide sidebar" : "Show sidebar",
                        symbol: "sidebar.leading", trailing: "⌥⌘L"
                    ) {
                        open = false
                        withMotion(Motion.snappy) { leftVisible.toggle() }
                    }
                    if !doc.isThumbnail {
                        PopoverMenuRow(
                            title: timelineVisible ? "Hide timeline" : "Show timeline",
                            symbol: "rectangle.bottomthird.inset.filled", trailing: "⌥⌘T"
                        ) {
                            open = false
                            withMotion(Motion.snappy) { timelineVisible.toggle() }
                        }
                    }
                    let panel = doc.soundStudio.active ? "mixer" : "inspector"
                    PopoverMenuRow(
                        title: (inspectorShown ? "Hide " : "Show ") + panel,
                        symbol: "sidebar.trailing", trailing: "⌥⌘I"
                    ) {
                        open = false
                        doc.toggleInspectorDock()
                    }
                    PopoverMenuDivider()
                }
                PopoverMenuRow(title: "Keyboard shortcuts", symbol: "keyboard", trailing: "⌘?") {
                    open = false
                    NotificationCenter.default.post(name: .showShortcuts, object: doc)
                }
                PopoverMenuRow(title: "Settings…", symbol: "gearshape", trailing: "⌘,") {
                    open = false
                    (NSApp.delegate as? AppDelegate)?.showSettings(nil)
                }
            }.padding(6).frame(width: 235)
        }
        .sheet(isPresented: $showScript) {
            ProjectScriptEditor(project: doc.url, scenes: doc.scenes) { showScript = false }.themedRoot()
        }
    }
}

private struct HomeLogoButton: View {
    @State private var hover = false
    var body: some View {
        Button {
            EditorWindowController.frontmost?.goHome(nil)
        } label: {
            LogoMark(height: 13)
                .padding(.horizontal, 6).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover ? UI.hover : .clear))
                .barHit()
        }
        .buttonStyle(.plain).cursor(.pointingHand)
        .onHover { h in withAnimation(UI.fade) { hover = h } }
        .help("All projects (⇧⌘H)")
        .padding(.leading, -6)
    }
}

private struct WorkspaceSwitch: View {
    let doc: EditorDocument
    let thumbnails: Bool
    let compact: Bool

    var body: some View {
        HStack(spacing: 1) {
            mode(.motion, "Motion", symbol: "film", key: "⌘1")
            mode(.sound, "Sound", symbol: "waveform", key: "⌘3")
                .disabled(!doc.canOpenSoundStudio && !doc.isThumbnail)
            if thumbnails {
                mode(.thumbnail, "Thumbnails", symbol: "photo.on.rectangle", key: "⌘2")
            }
        }
        .tabIndicator(for: doc.editorMode)
        .padding(3)
        .background(UI.panel, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UI.border))
    }

    private func mode(_ mode: EditorMode, _ title: String, symbol: String, key: String) -> some View {
        let active = doc.editorMode == mode
        return Button {
            guard !active else { return }
            ClickTrace.fired("workspace " + title)
            doc.switchWorkspace(mode)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(active ? UI.focus : UI.dim)
                if !compact || mode != .thumbnail {
                    Text(title).font(UI.small.weight(.medium)).lineLimit(1)
                }
            }
            .tabPill(
                selected: active, padding: compact ? 8 : 12, height: 26, gap: 0, hitHeight: 26)
        }
        .buttonStyle(.plain).cursor(.pointingHand)
        .help(title + " (" + key + ")")
        .accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : [])
    }
}

extension EditorDocument {
    func toggleInspectorDock() {
        withMotion(Motion.snappy) {
            if moment.isPresented || (AIPanelState.isOpen && !Pref.store.bool(forKey: Pref.aiFloating)) {
                hideMoment()
                PrefChanges.shared.write(Pref.aiPanel, false)
                PrefChanges.shared.write(Pref.rightVisible, true)
            } else {
                let visible = Pref.store.object(forKey: Pref.rightVisible) as? Bool ?? true
                PrefChanges.shared.write(Pref.rightVisible, !visible)
            }
        }
    }
}
