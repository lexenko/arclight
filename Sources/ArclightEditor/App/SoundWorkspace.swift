import ArclightCore
import SwiftUI

/// Sound uses a full-width time axis. Docking chat must not squeeze the waveform
/// between the two inspectors or change the motion editor's saved layout.
struct SoundWorkspaceLayout: Equatable {
    let browser: Double
    let inspector: Double
    let picture: Double
    let timeline: Double

    init(size: CGSize, browser: Double, inspector: Double, timeline: Double) {
        let panel = PanelWidths.handle
        let width = max(0, Double(size.width))
        let wantsInspector = inspector > 0 && width >= 680
        let wantsBrowser = browser > 0 && width >= (wantsInspector ? 1020 : 680)
        let leftMin = wantsBrowser ? 212.0 : 0
        let available = width - (wantsInspector ? panel : 0) - (wantsBrowser ? panel : 0)
        let canvasMin = min(490, max(360, available - leftMin - 300))
        self.inspector = wantsInspector ? min(max(300, inspector), available - leftMin - canvasMin) : 0
        self.browser = wantsBrowser ? min(max(212, browser), available - self.inspector - canvasMin) : 0
        picture = max(0, available - self.browser - self.inspector)
        self.timeline = min(max(178, timeline), max(150, Double(size.height) - 274))
    }
}

struct SoundWorkspace: View {
    let doc: EditorDocument
    let leftVisible: Bool
    let rightVisible: Bool
    @State private var browserWidth: Double = 248
    @State private var inspectorWidth: Double = 332
    @State private var timelineHeight: Double = 298
    @State private var showSounds = false
    @State private var showMix = false

    var body: some View {
        GeometryReader { proxy in
            let fit = SoundWorkspaceLayout(
                size: proxy.size, browser: leftVisible ? browserWidth : 0,
                inspector: rightVisible ? inspectorWidth : 0, timeline: timelineHeight)
            let inline = fit.browser > 0 && fit.inspector > 0 && proxy.size.width >= 1080
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if fit.browser > 0 {
                        StudioBrowser(doc: doc)
                            .frame(width: fit.browser).clipped()
                        SideResizeHandle(
                            width: $browserWidth, range: 212...390, growsRight: true, defaultWidth: 248,
                            fittedWidth: fit.browser)
                    }
                    ViewportView(doc: doc).frame(width: fit.picture).clipped()
                    if fit.inspector > 0 {
                        SideResizeHandle(
                            width: $inspectorWidth, range: 300...530, growsRight: false, defaultWidth: 332,
                            fittedWidth: fit.inspector)
                        SoundMixConsole(doc: doc).frame(width: fit.inspector).clipped()
                    }
                }
                .frame(maxHeight: .infinity)
                .clipped()
                ResizeHandle(height: Binding(get: { fit.timeline }, set: { timelineHeight = $0 }))
                if !inline {
                    HStack(spacing: 8) {
                        if fit.browser == 0 {
                            Button("Sounds") { showSounds.toggle() }
                                .buttonStyle(PillButtonStyle(compact: true))
                                .fastPopover(isPresented: $showSounds, edge: .top, align: .leading) {
                                    StudioBrowser(doc: doc).frame(width: 270, height: 420)
                                }
                        }
                        if fit.inspector == 0 {
                            Button("Inspector") { showMix.toggle() }
                                .buttonStyle(PillButtonStyle(compact: true))
                                .fastPopover(isPresented: $showMix, edge: .top, align: .leading) {
                                    SoundMixConsole(doc: doc).frame(width: 338, height: 470)
                                }
                        }
                        StudioPassageControls(doc: doc)
                        Spacer(minLength: 4)
                        if !doc.moment.reviewing {
                            StudioBeforeAfter(doc: doc, comparison: doc.soundStudio.comparison)
                        }
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(UI.panel)
                    Hairline()
                }
                TimelineView(doc: doc, presentation: .soundStudio, passageInTransport: inline).frame(
                    height: fit.timeline)
            }
            .onReceive(NotificationCenter.default.publisher(for: .openStudioLibrary)) { note in
                guard (note.object as? EditorDocument) === doc else { return }
                doc.soundStudio.browserTab = .library
                if fit.browser == 0 { showSounds = true }
            }
        }
    }
}

extension Notification.Name {
    static let openStudioLibrary = Notification.Name("Arclight.openStudioLibrary")
}

struct StudioPassageControls: View {
    let doc: EditorDocument
    var compact = false

    var body: some View {
        HStack(spacing: 6) {
            if let pinned = doc.moment.pinnedPassage {
                Label(
                    "Review  " + TransportBar.timecode(pinned.startSeconds) + " – "
                        + TransportBar.timecode(pinned.endSeconds),
                    systemImage: "lock.fill"
                )
                .font(UI.small.weight(.medium)).monospacedDigit().foregroundStyle(UI.focus)
                .help("This passage stays fixed while reviewing. Close review to edit the marks.")
            } else {
                ViewThatFits(in: .horizontal) {
                    if !compact { boundaries(compact: false).fixedSize() }
                    boundaries(compact: true).fixedSize()
                }
                if let range = doc.soundStudio.range {
                    SoundRangeChip(doc: doc, range: range).fixedSize()
                    ViewThatFits(in: .horizontal) {
                        if !compact {
                            Button("Loop passage") { doc.loopSoundRange() }
                                .buttonStyle(PillButtonStyle(compact: true)).fixedSize()
                        }
                        IconButton(symbol: "repeat", help: "Loop passage") { doc.loopSoundRange() }
                            .accessibilityLabel("Loop passage")
                    }
                    .help("Set the playback loop to this selection and cue its start")
                } else {
                    ViewThatFits(in: .horizontal) {
                        Text(compact ? "⇧ drag for passage" : "Shift-drag the ruler to select a passage")
                            .font(UI.small).foregroundStyle(UI.dim).fixedSize()
                        Color.clear.frame(width: 0)
                    }
                }
            }
        }
    }

    private func boundaries(compact: Bool) -> some View {
        HStack(spacing: 5) {
            Button(compact ? "In" : "Mark in") { doc.markSoundRangeBoundary(isStart: true) }
                .help("Start the sound selection at the playhead (I)")
            Button(compact ? "Out" : "Mark out") { doc.markSoundRangeBoundary(isStart: false) }
                .help("End the sound selection at the playhead (O)")
        }
        .buttonStyle(PillButtonStyle(compact: true))
    }
}

struct StudioBeforeAfter: View {
    let doc: EditorDocument
    let comparison: SoundComparisonState
    var compact = false
    @State private var options = false

    var body: some View {
        HStack(spacing: 6) {
            if comparison.hasBaseline {
                if comparison.preparing { ProgressView().controlSize(.mini) }
                if comparison.active {
                    ViewThatFits(in: .horizontal) {
                        if !compact { compareTabs(compact: false) }
                        compareTabs(compact: true)
                    }
                } else {
                    Button("Resume A/B") { doc.setSoundCompareSide(.b) }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .help("Clear solo and compare the current mix with A")
                }
                ViewThatFits(in: .horizontal) {
                    if comparison.error == nil && !doc.soundChangeSummary.isEmpty {
                        Button("Restore…") { options.toggle() }
                            .buttonStyle(PillButtonStyle(compact: true)).fixedSize()
                            .help("Review changes and restore sound from A")
                    }
                    IconButton(
                        symbol: comparison.error == nil ? "ellipsis.circle" : "exclamationmark.triangle.fill",
                        help: comparison.error ?? "Restore sound, update A or adjust comparison levels"
                    ) { options.toggle() }
                }
                .accessibilityLabel("Comparison options and restore")
                .fastPopover(isPresented: $options, edge: .top, align: .trailing) {
                    SoundCompareControls(doc: doc, comparison: comparison) { options = false }.frame(width: 328)
                }
            } else {
                Button {
                    doc.captureSoundBaseline()
                } label: {
                    Label(compact ? "Save A" : "Save A to compare", systemImage: "rectangle.split.2x1")
                }
                .buttonStyle(PillButtonStyle(compact: true)).fixedSize()
                .help(
                    "Remember the scene mix while you work. Compare or restore it before leaving the scene or Sound Studio."
                )
            }
        }
    }

    private func compareTabs(compact: Bool) -> some View {
        AnimatedTabs(
            options: SoundComparisonSide.allCases,
            selection: Binding(get: { comparison.side }, set: doc.setSoundCompareSide), fill: true
        ) { side in
            if compact { return side.title }
            return side == .a ? "A · Before" : (comparison.candidateLabel ?? "B · Current")
        }
        .frame(width: compact ? 76 : 184)
        .help("Compare the saved mix with the current edit (⇧⌘B)")
    }
}
