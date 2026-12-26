import ArclightCore
import SwiftUI

/// Both modes use the same minimums. A timeline that fits the stem controls
/// and a sidebar that fits the clip browser can switch modes without reflow.
struct SoundWorkspaceLayout: Equatable {
    static let minimumBrowser = 212.0
    static let minimumTimelineWidth = 736.0
    let browser: Double
    let inspector: Double
    let picture: Double
    let timeline: Double
    let dock: Double
    let dockMaximum: Double
    let autoFloat: Bool

    init(size: CGSize, browser: Double, inspector: Double, timeline: Double, dock: Double = 0) {
        let panel = PanelWidths.handle
        let total = max(0, Double(size.width))
        let maxDock = max(340, total - Self.minimumTimelineWidth - panel)
        let fitted = PanelWidths.fit(
            total: total, left: 0, right: 0, ai: dock > 0 ? min(max(340, dock), maxDock, 720) : 0,
            minimumCenter: Self.minimumTimelineWidth)
        self.dock = fitted.ai
        dockMaximum = max(340, min(maxDock, fitted.aiMaximum))
        autoFloat = fitted.autoFloat
        let width = total - (fitted.ai > 0 ? fitted.ai + panel : 0)
        let wantsInspector = fitted.ai == 0 && inspector > 0 && width >= 680
        let wantsBrowser = browser > 0 && width >= (wantsInspector ? 1020 : 680)
        let leftMin = wantsBrowser ? Self.minimumBrowser : 0
        let available = width - (wantsInspector ? panel : 0) - (wantsBrowser ? panel : 0)
        let canvasMin = min(600, max(360, available - leftMin - (wantsInspector ? min(maxDock, inspector) : 0)))
        self.inspector = wantsInspector ? min(max(300, inspector), maxDock, available - leftMin - canvasMin) : 0
        self.browser = wantsBrowser ? min(max(leftMin, browser), available - self.inspector - canvasMin) : 0
        picture = max(0, available - self.browser - self.inspector)
        self.timeline = min(max(140, timeline), max(140, Double(size.height) - 274))
    }
}

/// The passage belongs to the ruler. This slot remains available with either
/// sidebar hidden, and marking a range never adds a second transport row.
struct StudioPassageControls: View {
    let doc: EditorDocument

    var body: some View {
        HStack(spacing: 5) {
            let compact = doc.moment.pinnedPassage != nil || doc.soundStudio.range != nil
            StudioTrackMenu(doc: doc, compact: compact)
            if let pinned = doc.moment.pinnedPassage {
                Label(
                    TransportBar.timecode(pinned.startSeconds) + " – " + TransportBar.timecode(pinned.endSeconds),
                    systemImage: "lock.fill"
                )
                .font(UI.monoSmall).lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(UI.focus)
                .help("This passage stays fixed while reviewing. Close review to edit the marks.")
            } else if let range = doc.soundStudio.range {
                SoundRangeChip(doc: doc, range: range)
                IconButton(symbol: "repeat", help: "Loop passage and cue its start") { doc.loopSoundRange() }
                    .accessibilityLabel("Loop passage")
                Spacer(minLength: 0)
                Button("In") { doc.markSoundRangeBoundary(isStart: true) }.help("Mark start here (I)")
                Button("Out") { doc.markSoundRangeBoundary(isStart: false) }.help("Mark end here (O)")
            } else {
                Spacer(minLength: 0)
                if doc.soundTrackCount > 0 {
                    let hasOpenGroup = !doc.soundStudio.expandedStems.isDisjoint(with: doc.soundGroups)
                    Button(hasOpenGroup ? "Fold tracks" : "Show tracks") {
                        doc.soundStudio.expandedStems = hasOpenGroup ? [] : doc.soundGroups
                    }
                    .fixedSize()
                    .help(hasOpenGroup ? "Collapse all groups" : "Show every clip on its own track")
                }
            }
        }
        .buttonStyle(PillButtonStyle(compact: true))
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.tabs, value: doc.soundStudio.range != nil)
    }
}

private struct StudioTrackMenu: View {
    let doc: EditorDocument
    let compact: Bool

    var body: some View {
        let total = doc.soundTrackCount
        let title = total == 0 ? "Tracks" : total == 1 ? "1 track" : "\(total) tracks"
        ThemedMenu(title: title, symbol: compact ? "list.bullet" : nil) { dismiss in
            StudioTrackOptions(doc: doc, dismiss: dismiss)
        }.help("Jump to a group, import audio, mark a passage or change the track layout")
    }
}

private struct StudioTrackOptions: View {
    let doc: EditorDocument
    let dismiss: () -> Void
    @State private var importing = false

    var body: some View {
        let studio = doc.soundStudio
        if importing {
            PopoverMenuRow(title: "Tracks", symbol: "chevron.left") { importing = false }
            PopoverMenuSection("Import audio into")
            ForEach(SoundStemRole.ordered) { role in
                PopoverMenuRow(title: role.title, symbol: SoundStemStyle.symbol(for: role)) {
                    dismiss()
                    doc.importSound(role: role)
                }
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Scene reference audio…", symbol: "waveform") {
                dismiss()
                doc.importAudio()
            }
        } else {
            let summary = StudioStemSummary(doc.scene)
            let groups = summary.occupied
            if !groups.isEmpty || studio.showEmptyStems {
                PopoverMenuSection("Go to track group")
                ForEach(studio.trackRoles(occupied: groups)) { role in
                    PopoverMenuRow(
                        title: role.title, symbol: SoundStemStyle.symbol(for: role),
                        trailing: "\(summary[role])"
                    ) {
                        dismiss()
                        studio.focusedStem = role
                        studio.expandedStems.insert(role)
                        studio.revealRole = role
                    }
                }
                PopoverMenuDivider()
            }
            PopoverMenuRow(title: "Import audio into…", symbol: "square.and.arrow.down", hasSubmenu: true) {
                importing = true
            }
            if doc.moment.pinnedPassage == nil {
                PopoverMenuRow(title: "Mark passage start", symbol: "arrow.right.to.line", trailing: "I") {
                    dismiss()
                    doc.markSoundRangeBoundary(isStart: true)
                }
                PopoverMenuRow(title: "Mark passage end", symbol: "arrow.left.to.line", trailing: "O") {
                    dismiss()
                    doc.markSoundRangeBoundary(isStart: false)
                }
            }
            PopoverMenuDivider()
            PopoverMenuRow(
                title: studio.tallTimeline ? "Restore timeline" : "Enlarge timeline",
                symbol: studio.tallTimeline ? "arrow.down.to.line" : "arrow.up.to.line"
            ) {
                dismiss()
                studio.tallTimeline.toggle()
            }
            if !groups.isSubset(of: studio.expandedStems) {
                PopoverMenuRow(title: "Expand all groups", symbol: "chevron.down") {
                    dismiss()
                    studio.expandedStems = groups
                }
            }
            PopoverMenuRow(title: "Show automation", checked: studio.showsAutomation) {
                dismiss()
                studio.showsAutomation.toggle()
            }
            PopoverMenuRow(title: "Show empty groups", checked: studio.showEmptyStems) {
                dismiss()
                studio.showEmptyStems.toggle()
            }
        }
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
                    if !compact && comparison.error == nil && !doc.soundChangeSummary.isEmpty {
                        Button("Restore…") { options.toggle() }
                            .buttonStyle(PillButtonStyle(compact: true)).fixedSize()
                            .help("Review changes and restore sound from A")
                    }
                    if comparison.preparing {
                        Button {
                            options.toggle()
                        } label: {
                            ProgressView().controlSize(.mini).frame(width: 24, height: 22).barHit()
                        }
                        .buttonStyle(.plain).cursor(.pointingHand).help(
                            "Preparing comparison · open comparison options")
                    } else {
                        IconButton(
                            symbol: comparison.error == nil ? "ellipsis.circle" : "exclamationmark.triangle.fill",
                            help: comparison.error ?? "Restore sound, update A or adjust comparison levels"
                        ) { options.toggle() }
                    }
                }
                .accessibilityLabel("Comparison options and restore")
                .fastPopover(isPresented: $options, edge: .top, align: .trailing) {
                    SoundCompareControls(doc: doc, comparison: comparison) { options = false }.frame(width: 328)
                }
            }
        }
        .animation(Motion.tabs, value: comparison.hasBaseline)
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
