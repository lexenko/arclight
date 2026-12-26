import SwiftUI

struct ViewerChrome: View {
    @Bindable var doc: EditorDocument
    let vp: ViewportState
    static let inset: CGFloat = 8

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(align: .inline, right: .full)
            row(align: .menu, right: .full)
            row(align: .menu, right: .menu)
        }
        .padding(Self.inset)
    }

    private func row(align: CanvasToolbar.AlignStyle, right: ViewerToolbar.Style) -> some View {
        HStack(alignment: .top, spacing: 8) {
            CanvasToolbar(doc: doc, vp: vp, align: align)
            Spacer(minLength: 0)
            if doc.moment.reviewing {
                Label(doc.moment.side == .a ? "Before" : "Proposed", systemImage: "rectangle.split.2x1")
                    .font(UI.small.weight(.medium)).foregroundStyle(doc.moment.side == .b ? UI.focus : UI.label2)
                    .padding(.horizontal, 6).frame(height: 22)
                    .modifier(ToolbarPill())
                Spacer(minLength: 0)
            }
            ViewerToolbar(doc: doc, style: right)
        }
    }
}

private struct ToolbarPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 7).fill(UI.panel.opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.border))
            .fixedSize()
    }
}

private struct CanvasToolbar: View {
    enum AlignStyle { case inline, menu }
    @Bindable var doc: EditorDocument
    let vp: ViewportState
    var align: AlignStyle = .inline

    var body: some View {
        HStack(spacing: 2) {
            ZoomControl(vp: vp, thumbnail: doc.isThumbnail)
            Hairline(vertical: true).frame(height: 16).padding(.horizontal, 3)
            GuidesMenu(doc: doc)
            let n = doc.selectedLayerIds.count
            if n >= 1 && !doc.moment.reviewing && !doc.soundStudio.active {
                Hairline(vertical: true).frame(height: 16).padding(.horizontal, 3)
                if align == .inline { AlignButtons(doc: doc, count: n) } else { AlignMenu(doc: doc, count: n) }
            }
        }
        .modifier(ToolbarPill())
        .animation(Motion.tabs, value: doc.soundStudio.active)
    }
}

private struct ZoomControl: View {
    let vp: ViewportState
    let thumbnail: Bool
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            HStack(spacing: 3) {
                Text(vp.isFit ? "Fit" : ViewZoom.label(vp.scale)).font(UI.monoSmall).foregroundStyle(UI.text)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(UI.dim)
            }
            .padding(.horizontal, 6).frame(minWidth: 44, minHeight: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear))
            .barHit()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help("Choose Fit to center the canvas. Pinch or ⌘-scroll to zoom, Space-drag to pan.")
        .cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuRow(title: "Fit", trailing: thumbnail ? "⇧2" : "⌘0", checked: vp.isFit) {
                    popover = false
                    withMotion(UI.snappy) { vp.fit() }
                }
                PopoverMenuDivider()
                ForEach(ViewZoom.presets, id: \.self) { z in
                    PopoverMenuRow(title: ViewZoom.label(z), checked: !vp.isFit && abs(vp.scale - z) < 0.01) {
                        popover = false
                        vp.setScale(z)
                    }
                }
                PopoverMenuDivider()
                PopoverMenuRow(title: "Zoom in") {
                    popover = false; vp.zoom(by: 1.25, at: nil)
                }
                PopoverMenuRow(title: "Zoom out") {
                    popover = false; vp.zoom(by: 0.8, at: nil)
                }
            }
            .padding(6)
            .frame(width: 170)
        }
    }
}

private struct GuidesMenu: View {
    @Bindable var doc: EditorDocument
    @Preference(Pref.rulers) private var rulers = false
    @Preference(Pref.centerLines) private var center = false
    @Preference(Pref.safeAreas) private var safe = false
    @Preference(Pref.thirds) private var thirds = false
    @Preference(Pref.timestampBadge) private var badge = true
    @Preference(Pref.feedThumbnail) private var feed = false
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            Image(systemName: "grid").font(.system(size: 11, weight: .medium))
                .foregroundStyle(
                    rulers || center || safe || thirds ? UI.accent : (hover || popover ? UI.text : UI.dim)
                )
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear))
                .barHit()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help("Guides: rulers, centre lines, safe areas, rule of thirds · snapping")
        .cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuSection("Guides")
                PopoverMenuToggle(title: "Rulers", isOn: $rulers)
                PopoverMenuToggle(title: "Centre lines", isOn: $center)
                PopoverMenuToggle(title: "Safe areas (90% / 80%)", isOn: $safe)
                PopoverMenuToggle(title: "Rule of thirds", isOn: $thirds)
                if doc.isThumbnail {
                    PopoverMenuDivider()
                    PopoverMenuToggle(title: "YouTube timestamp badge", isOn: $badge)
                    PopoverMenuToggle(title: "Feed-size preview", isOn: $feed)
                }
                PopoverMenuDivider()
                PopoverMenuToggle(title: "Snapping (hold ⌘ to bypass)", isOn: $doc.snapping, trailing: "N")
            }
            .padding(6)
            .frame(width: 240)
        }
    }
}

private func alignModes(_ count: Int) -> [AlignMode] { AlignMode.allCases.filter { !$0.isDistribute || count >= 3 } }
private func alignHelp(_ m: AlignMode, _ count: Int) -> String {
    m.title + (count == 1 && !m.isDistribute ? " (to canvas)" : "")
}

private struct AlignButtons: View {
    @Bindable var doc: EditorDocument
    let count: Int

    var body: some View {
        ForEach(alignModes(count), id: \.self) { m in
            IconButton(symbol: m.symbol, help: alignHelp(m, count)) { doc.align(m) }
        }
    }
}

private struct AlignMenu: View {
    @Bindable var doc: EditorDocument
    let count: Int
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            Image(systemName: "align.horizontal.left").font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear))
                .barHit()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help(count == 1 ? "Align to the canvas" : "Align and distribute the selected layers")
        .cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(alignModes(count), id: \.self) { m in
                    PopoverMenuRow(title: alignHelp(m, count), symbol: m.symbol) {
                        popover = false
                        doc.align(m)
                    }
                }
            }
            .padding(6)
            .frame(width: 210)
        }
    }
}

private struct ViewerToolbar: View {
    enum Style { case full, menu }
    @Bindable var doc: EditorDocument
    var style: Style = .full
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: 2) {
            if let b = doc.busy {
                ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 18, height: 18).help(b)
                if style == .full { Text(b).font(UI.small).foregroundStyle(UI.dim).lineLimit(1).padding(.trailing, 6) }
            }
            if style == .full {
                IconButton(
                    symbol: doc.viewerOnly ? "rectangle.split.3x1" : "rectangle",
                    help: doc.viewerOnly ? "Show the panels again (⌘F)" : "Viewer only — hide the panels (⌘F)",
                    active: doc.viewerOnly
                ) { doc.viewerOnly.toggle() }
                IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: "Cinema viewer — full screen (P)") {
                    doc.onCinemaChange?(true)
                }
            } else {
                Button {
                    popover.toggle()
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(doc.viewerOnly ? UI.accent : (hover || popover ? UI.text : UI.dim))
                        .frame(width: 24, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear)
                        )
                        .barHit()
                }
                .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
                .help("Viewer: viewer only, cinema")
                .cursor(.pointingHand)
                .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
                    VStack(alignment: .leading, spacing: 2) {
                        PopoverMenuToggle(title: "Viewer Only", isOn: $doc.viewerOnly, trailing: "⌘F")
                        PopoverMenuRow(
                            title: "Cinema Viewer", symbol: "arrow.up.left.and.arrow.down.right", trailing: "P"
                        ) {
                            popover = false
                            doc.onCinemaChange?(true)
                        }
                    }
                    .padding(6)
                    .frame(width: 190)
                }
            }
        }
        .modifier(ToolbarPill())
    }
}
