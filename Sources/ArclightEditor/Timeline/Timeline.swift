import AppKit
import ArclightCore
import SwiftUI

struct TLRow: Identifiable {
    let node: Node
    let prop: String?
    let depth: Int
    var id: String { prop.map { "\(node.id).\($0)" } ?? node.id }
}

enum TL {
    static let nameW: CGFloat = 250
    static var rowH: CGFloat {
        let v = number(Pref.layerRowHeight)
        return v > 0 ? clamp(CGFloat(v), rowRange).rounded() : LayerDensity.current.rowHeight
    }
    static let rowRange: ClosedRange<CGFloat> = 22...120
    static let rulerH: CGFloat = 40
    static let markerBandH: CGFloat = 18
    static var audioH: CGFloat { laneHeight(Pref.audioLaneHeight, default: 46) }
    static var soundsRowH: CGFloat { laneHeight(Pref.soundsLaneHeight, default: 34) }
    static func soundsH(rows: Int) -> CGFloat { soundsRowH * CGFloat(max(rows, 1)) + 4 }
    static let stemRowH: CGFloat = 40
    static let stemLaneH: CGFloat = 36
    static let laneRange: ClosedRange<CGFloat> = 28...240

    private static func clamp(_ v: CGFloat, _ r: ClosedRange<CGFloat>) -> CGFloat {
        min(max(v, r.lowerBound), r.upperBound)
    }

    private static func number(_ key: String) -> Double {
        (PrefChanges.shared.read(key) as? NSNumber)?.doubleValue ?? 0
    }

    private static func laneHeight(_ key: String, default d: CGFloat) -> CGFloat {
        let v = number(key)
        return v > 0 ? clamp(CGFloat(v), laneRange).rounded() : d
    }

    static func resize(_ key: String, by delta: CGFloat) {
        let row = key == Pref.layerRowHeight
        let stored = Pref.store.double(forKey: key)
        let now = stored > 0 ? CGFloat(stored) : row ? rowH : key == Pref.audioLaneHeight ? audioH : soundsRowH
        let h = clamp(now + delta, row ? rowRange : laneRange)
        guard h != now else { return }
        PrefChanges.shared.write(key, Double(h))
        if row {
            let d = (h.rounded() >= 36 ? LayerDensity.detailed : .compact).rawValue
            if Pref.store.string(forKey: Pref.layerDensity) != d { PrefChanges.shared.write(Pref.layerDensity, d) }
        }
    }

    static func keyTimes(_ r: TLRow) -> [Double] {
        let start = r.node.start ?? 0
        let props = r.prop.map { [$0] } ?? Array(r.node.props.keys)
        var ts = Set<Double>()
        for k in props {
            if case .keys(let ks)? = r.node.props[k] {
                for kf in ks { ts.insert(((start + kf.t) * 1000).rounded() / 1000) }
            }
        }
        return ts.sorted()
    }
}

struct TimeMap {
    static let inset: CGFloat = 8
    let offset: Double, pps: CGFloat
    init(doc: EditorDocument, width: CGFloat) {
        offset = doc.tlOffset
        pps = max(width - Self.inset, 1) / CGFloat(max(doc.tlVisible, 0.01))
    }
    func x(_ t: Double) -> CGFloat { Self.inset + CGFloat(t - offset) * pps }
    func t(_ x: CGFloat) -> Double { offset + Double((x - Self.inset) / pps) }
    var snapTolerance: Double { Double(6 / pps) }
}

struct TimelineView: View {
    let doc: EditorDocument
    @State private var scroll = TimelineScrollMonitor()
    @State private var layersPosition = TrackPosition()
    @State private var stemsPosition = TrackPosition()

    var body: some View {
        let isStudio = doc.soundStudio.active
        VStack(spacing: 0) {
            TransportBar(doc: doc, isSoundStudio: isStudio)
            Hairline()
            GeometryReader { geo in
                let names = TL.nameW
                let trackW = max(geo.size.width - names - 1, 50)
                let viewH = max(geo.size.height - TL.rulerH - 1, 60)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        TabPage(selection: isStudio) {
                            if isStudio {
                                if let focus = doc.soundStudio.performance, doc.focusedPerformance != nil {
                                    PerformanceHeader(doc: doc, focus: focus)
                                } else {
                                    SoundStudioTrackListHeader(width: names, doc: doc)
                                }
                            } else {
                                LayerListHeader(doc: doc)
                            }
                        }
                        .frame(width: names)
                        Hairline(vertical: true)
                        Ruler(doc: doc, width: trackW, isSoundStudio: isStudio)
                    }
                    .frame(height: TL.rulerH)
                    Hairline()
                    TabPage(selection: isStudio) {
                        if isStudio {
                            if let focus = doc.soundStudio.performance, let part = doc.focusedPerformance {
                                PerformanceEditor(doc: doc, part: part, focus: focus, width: trackW)
                            } else {
                                soundStudioTracks(trackW: trackW, viewH: viewH, names: names)
                            }
                        } else {
                            motionTracks(trackW: trackW, viewH: viewH)
                        }
                    }
                }
                .onAppear { scroll.attach(doc) }
                .onChange(of: doc.selection) { _, selection in
                    // An explicit picture selection takes priority over where the list was parked.
                    if isStudio, selection != nil { layersPosition.scene = nil }
                }
                .onChange(of: doc.scene) { _, s in
                    let ui = doc.timelineUI
                    let k = KeyEdit.existing(s, ui.selectedKeys)
                    if k != ui.selectedKeys { ui.selectedKeys = k }
                }
                .onDisappear { scroll.detach() }
                .onChange(of: geo.frame(in: .global), initial: true) { _, f in
                    scroll.region = f
                    scroll.trackX = f.minX + names + 1
                    scroll.trackW = trackW
                }
            }
        }
        .background(UI.panel)
    }

    private func soundStudioTracks(trackW: CGFloat, viewH: CGFloat, names: CGFloat) -> some View {
        let layout = doc.soundStemLayout(includeReference: true)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    SoundStemHeaderColumn(doc: doc, layout: layout)
                        .frame(width: names, alignment: .top)
                    Hairline(vertical: true)
                    SoundStemTracksView(doc: doc, layout: layout, width: trackW)
                }
                .frame(minHeight: max(layout.totalHeight, viewH), alignment: .top)
                .trackPosition(stemsPosition, scene: doc.scene.id, proxy: proxy)
            }
            .scrollIndicators(.visible)
            .onChange(of: doc.soundStudio.revealClip, initial: true) { _, key in
                guard let key else { return }
                proxy.scrollTo(key, anchor: .center)
                doc.soundStudio.revealClip = nil
            }
            .onChange(of: doc.soundStudio.revealRole) { _, role in
                guard let role else { return }
                proxy.scrollTo(role, anchor: .top)
                doc.soundStudio.revealRole = nil
            }
        }
    }

    private enum LaneAnchor { case sounds }

    private func motionTracks(trackW: CGFloat, viewH: CGFloat) -> some View {
        let rows = doc.layerRows()
        let expanded = !doc.motionSoundsCollapsed
        let soundsH = TL.soundsH(rows: expanded ? doc.soundRowCount + 1 : 1)
        let lanesH =
            (doc.scene.audio != nil ? TL.audioH + 1 : 0)
            + (doc.scene.sounds?.isEmpty == false ? soundsH + 1 : 0)
        let rowsH = max(viewH - lanesH, 60)
        let pinAudio = !expanded && lanesH + 2 * TL.rowH <= viewH
        let audio = VStack(spacing: 0) {
            if doc.scene.audio != nil {
                HStack(spacing: 0) {
                    AudioLaneHeader(doc: doc).frame(width: TL.nameW)
                    Hairline(vertical: true)
                    AudioLane(doc: doc, width: trackW)
                }
                .frame(height: TL.audioH)
                .reportsLane(Pref.audioLaneHeight, to: scroll)
                Hairline()
            }
            if doc.scene.sounds?.isEmpty == false {
                HStack(spacing: 0) {
                    SoundsLaneHeader(doc: doc).frame(width: TL.nameW)
                    Hairline(vertical: true)
                    VStack(spacing: 0) {
                        SoundOverview(doc: doc, width: trackW)
                        if expanded { SoundsLane(doc: doc, width: trackW) }
                    }
                }
                .frame(height: soundsH)
                .id(LaneAnchor.sounds)
                .reportsLane(Pref.soundsLaneHeight, to: scroll)
                Hairline()
            }
        }
        let layers = HStack(alignment: .top, spacing: 0) {
            NamesColumn(doc: doc, rows: rows).frame(width: TL.nameW, alignment: .top)
                .frame(minHeight: rowsH, alignment: .top)
                .overlay(alignment: .bottom) {
                    let room = rowsH - CGFloat(rows.count) * TL.rowH
                    if room >= 56,
                        doc.scene.nodes.isEmpty
                            || (!doc.layerUI.filter.isEmpty
                                && rows.allSatisfy({ LayerTree.isPinned($0.node.id) }))
                    {
                        EmptyTimelineNote(doc: doc).frame(height: room).allowsHitTesting(false)
                    } else if room >= 60, Pref.chatEnabled, doc.layerUI.filter.isEmpty {
                        // Keep the familiar bottom-left Chat shortcut on short
                        // timelines without covering a layer or costing a row.
                        TimelineChatShortcut(doc: doc)
                    }
                }
            Hairline(vertical: true)
            Tracks(doc: doc, rows: rows, width: trackW, minHeight: rowsH, viewportHeight: viewH)
        }
        .frame(minHeight: max(CGFloat(rows.count) * TL.rowH, rowsH), alignment: .top)
        return VStack(spacing: 0) {
            if pinAudio { audio }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        if !pinAudio { audio }
                        layers
                    }
                    .trackPosition(layersPosition, scene: doc.scene.id, proxy: proxy)
                }
                .scrollIndicators(.never)
                .onChange(of: expanded, initial: true) { wasExpanded, isExpanded in
                    if wasExpanded == isExpanded && layersPosition.scene == doc.scene.id { return }
                    if isExpanded && !wasExpanded {
                        proxy.scrollTo(LaneAnchor.sounds, anchor: .top)
                        return
                    }
                    guard let selection = doc.selection, let index = rows.firstIndex(where: { $0.id == selection })
                    else { return }
                    // Keep a full neighboring layer and leave room for the first property.
                    let visible = Int(rowsH / TL.rowH)
                    if index >= visible {
                        proxy.scrollTo(rows[max(0, index - max(0, visible - 2))].id, anchor: .top)
                    } else {
                        proxy.scrollTo(selection)
                    }
                }
                .onChange(of: doc.selection) { _, selection in
                    guard let selection, doc.layerUI.dragging.isEmpty, !doc.inGesture,
                        rows.contains(where: { $0.id == selection })
                    else { return }
                    proxy.scrollTo(selection)
                }
            }
        }
    }
}

private struct SoundStudioTrackListHeader: View {
    let width: CGFloat
    let doc: EditorDocument

    var body: some View {
        HStack(spacing: 6) {
            StudioPassageControls(doc: doc)
            IconButton(
                symbol: "point.topleft.down.to.point.bottomright.curvepath",
                help: doc.soundStudio.showsAutomation ? "Hide automation curves" : "Show automation curves",
                active: doc.soundStudio.showsAutomation
            ) {
                doc.soundStudio.showsAutomation.toggle()
            }
            TimelineMenu(title: "Import audio", symbol: "plus") { dismiss in
                PopoverMenuSection("Import into stem")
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
            }
            .help("Import audio into a stem")
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(width: width, height: TL.rulerH)
        .background(UI.panel)
    }
}

/// Preserve each list's vertical position when switching modes. Recording an
/// offset must not invalidate the timeline on every scroll event.
private final class TrackPosition {
    var scene: String?
    var offset: CGFloat = 0
}

extension View {
    fileprivate func trackPosition(_ position: TrackPosition, scene: String, proxy: ScrollViewProxy) -> some View {
        let target = ObjectIdentifier(position)
        return id(target).background {
            GeometryReader { geo in
                let viewport = geo.bounds(of: .scrollView)
                Color.clear
                    .onAppear {
                        guard position.scene == scene, let viewport else { return }
                        let travel = geo.size.height - viewport.height
                        guard travel > 0, position.offset > 0 else { return }
                        // Align the same fraction of the content and viewport to restore a point offset.
                        let anchor = UnitPoint(x: 0, y: min(1, position.offset / travel))
                        proxy.scrollTo(target, anchor: anchor)
                    }
                    .onChange(of: viewport?.minY) { _, y in
                        guard let y else { return }
                        position.scene = scene
                        position.offset = max(0, y)
                    }
            }
        }
    }

    func reportsLane(_ key: String, to monitor: TimelineScrollMonitor) -> some View {
        background(
            GeometryReader { g in
                Color.clear
                    .onChange(of: g.frame(in: .global), initial: true) { _, f in monitor.lanes[key] = f }
                    .onDisappear { monitor.lanes[key] = nil }
            })
    }
}

private struct EmptyTimelineNote: View {
    let doc: EditorDocument

    var body: some View {
        VStack(spacing: 3) {
            Text(doc.scene.nodes.isEmpty ? "No layers yet" : "No matching layers")
                .font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
            Text(doc.scene.nodes.isEmpty ? "Add a layer or drop media on the canvas." : "Try another filter.")
                .font(UI.small).foregroundStyle(UI.dim)
        }.multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, 12)
    }
}

private struct TimelineChatShortcut: View {
    let doc: EditorDocument
    @Preference(Pref.aiPanel) private var open = false
    @State private var hovering = false

    var body: some View {
        let visible = open && !doc.moment.isPresented
        Button {
            withMotion(Motion.snappy) {
                open = !visible
                doc.hideMoment()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: visible ? "bubble.left.fill" : "bubble.left")
                Text(visible ? "Close Chat" : "Ask in Chat")
                Spacer()
                Text("⌥⌘A").font(UI.monoSmall).foregroundStyle(UI.dim)
            }
            .font(UI.small.weight(.medium)).foregroundStyle(visible ? UI.focus : UI.label2)
            .padding(.horizontal, 10).frame(height: 32)
            .background(hovering ? UI.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.cursor(.pointingHand).padding(8)
    }
}
