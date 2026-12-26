import AppKit
import ArclightCore
import SwiftUI

struct TopBar: View {
    let doc: EditorDocument
    let export: () -> Void
    @Preference(Pref.thumbnails) private var thumbnails = false
    @State private var renamingProject = false
    @State private var width: CGFloat = 1600
    @State private var leading: CGFloat = TopBar.defaultLeading
    @State private var height: CGFloat = TopBar.defaultHeight
    private static let defaultHeight: CGFloat = 42
    private static let defaultLeading: CGFloat = 76
    private static let compactLeading: CGFloat = 12

    private enum Density: Int, Comparable {
        case compact, medium, full
        static func < (a: Density, b: Density) -> Bool { a.rawValue < b.rawValue }
    }

    private var density: Density { width >= 1400 ? .full : width >= 1220 ? .medium : .compact }

    var body: some View {
        HStack(spacing: 8) {
            HomeLogoButton()
            if let preview = ArclightVersion.preview {
                Text("PREVIEW").font(UI.monoSmall).foregroundStyle(UI.accent)
                    .fixedSize().help(preview).accessibilityLabel("Preview build \(preview)")
            }
            Text("/").foregroundStyle(UI.faint)
            InlineRename(
                text: doc.project.name, placeholder: "Project name", bold: true, editing: $renamingProject,
                help: "Project — click to rename"
            ) { n in
                doc.renameProject(n)
                let own = NSApp.windows.first { ($0.windowController as? EditorWindowController)?.doc === doc }
                own?.title = doc.project.name
            }
            .layoutPriority(1)
            if thumbnails || doc.isThumbnail {
                WorkspaceSwitch(doc: doc).fixedSize().layoutPriority(3)
            }
            if doc.canOpenSoundStudio {
                SoundStudioToggle(doc: doc, compact: width < 1070).fixedSize().layoutPriority(3)
            }
            if !doc.isEmptyWorkspace {
                Text("/").foregroundStyle(UI.faint)
                SceneNameRename(doc: doc)
            }
            Spacer(minLength: 12)
            right.fixedSize().layoutPriority(2)
        }
        .padding(.leading, leading).padding(.trailing, 12).frame(height: height)
        .environment(\.barHitHeight, height)
        .background(WindowDragArea())
        .background(UI.bg)
        .background(
            GeometryReader { g in
                Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w }
            }
        )
        .background(
            WindowObserver { w in
                leading = TopBar.leading(for: w); height = TopBar.height(for: w)
            }
        )
        .animation(UI.fade, value: density)
        .onReceive(NotificationCenter.default.publisher(for: .renameProject)) { n in
            if (n.object as? EditorDocument) === doc { renamingProject = true }
        }
    }

    private var right: some View {
        HStack(spacing: 8) {
            if !doc.viewerOnly { PanelToggles(doc: doc) }
            ProblemsButton(doc: doc)
            if let b = doc.busy {
                let exporting = doc.exportJob.running
                Button {
                    if exporting { export() }
                } label: {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                        if density == .full { Text(b).font(UI.small).foregroundStyle(UI.dim).lineLimit(1) }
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
            if Pref.scriptEnabled { ProjectScriptButton(doc: doc, compact: density == .compact) }
            if !doc.isThumbnail {
                CanvasMenu(doc: doc, showFPS: density > .compact)
            }
            IconButton(symbol: "keyboard", help: "Keyboard shortcuts (⌘?)") {
                NotificationCenter.default.post(name: .showShortcuts, object: doc)
            }
            IconButton(symbol: "gearshape", help: "Settings (⌘,)") {
                (NSApp.delegate as? AppDelegate)?.showSettings(nil)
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
            .outlinedChip(hover: hover || popover, height: 26, cornerRadius: 6)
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

private struct PanelToggles: View {
    let doc: EditorDocument
    @Preference(Pref.leftVisible) private var leftVisible = true
    @Preference(Pref.timelineVisible) private var timelineVisible = true
    @Preference(Pref.rightVisible) private var rightVisible = true

    var body: some View {
        HStack(spacing: 1) {
            PanelToggleButton(
                symbol: "sidebar.leading",
                active: leftVisible,
                help: leftVisible ? "Hide left sidebar (⌥⌘L)" : "Show left sidebar (⌥⌘L)"
            ) { withMotion(Motion.snappy) { leftVisible.toggle() } }
            if !doc.isThumbnail && !doc.soundStudio.active {
                PanelToggleButton(
                    symbol: "rectangle.bottomthird.inset.filled",
                    active: timelineVisible,
                    help: timelineVisible ? "Hide timeline (⌥⌘T)" : "Show timeline (⌥⌘T)"
                ) { withMotion(Motion.snappy) { timelineVisible.toggle() } }
            }
            PanelToggleButton(
                symbol: "sidebar.trailing",
                active: rightVisible,
                help: doc.soundStudio.active
                    ? (rightVisible ? "Hide Mix Console (⌥⌘I)" : "Show Mix Console (⌥⌘I)")
                    : (rightVisible ? "Hide properties inspector (⌥⌘I)" : "Show properties inspector (⌥⌘I)")
            ) { withMotion(Motion.snappy) { rightVisible.toggle() } }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(UI.panel))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.border))
    }
}

private struct PanelToggleButton: View {
    let symbol: String
    let active: Bool
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? UI.text : (hover ? UI.label2 : UI.faint))
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(hover ? UI.hover : (active ? UI.selected.opacity(0.65) : .clear))
                )
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }.help(help)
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

struct WorkspaceSwitch: View {
    let doc: EditorDocument
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Workspace.allCases) { ws in
                let on = (doc.switching ?? doc.workspace) == ws
                Button {
                    ClickTrace.fired("workspace \(ws.rawValue)")
                    doc.switchWorkspace(ws)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: ws.symbol).font(.system(size: 11))
                        Text(ws.title).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1)
                    }
                    .tabPill(
                        selected: on, padding: 8, height: 24, cornerRadius: 6, gap: 1, hitHeight: nil,
                        id: "workspace", in: ns)
                }
                .buttonStyle(TracedPlainButtonStyle(name: "workspace \(ws.rawValue)")).cursor(.pointingHand)
                .help(
                    ws == .motion
                        ? "Motion: scenes and the timeline (⌘1)"
                        : "\(ws.title) — YouTube thumbnails and Shorts covers (⌘2)")
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8).fill(UI.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(UI.border))
    }
}

struct SoundStudioToggle: View {
    let doc: EditorDocument
    var compact = false
    @State private var hover = false

    private var active: Bool { doc.soundStudio.active }

    var body: some View {
        Button {
            ClickTrace.fired("sound studio toggle")
            doc.toggleSoundStudio()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                if !compact {
                    Text("Sound Studio")
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .lineLimit(1)
                }
            }
            .outlinedChip(hover: hover, on: active, padding: compact ? 7 : 9, height: 26, cornerRadius: 7)
        }
        .buttonStyle(.plain).cursor(.pointingHand)
        .onHover { hover = $0 }
        .accessibilityLabel("Sound Studio")
        .accessibilityValue(active ? "On" : "Off")
        .help(active ? "Exit Sound Studio (⌘3 or ⌘1)" : "Open Sound Studio (⌘3)")
    }
}
