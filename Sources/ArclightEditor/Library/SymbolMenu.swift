import AppKit
import ArclightCore
import SwiftUI

/// Custom popover view for picking a symbol (as its own layer, a 3D repeater crowd, or inside a selected repeater).
struct SymbolsPickerPage: View {
    let doc: EditorDocument
    let back: () -> Void
    let close: () -> Void
    @State private var mode = 0
    @State private var pack: String = ""

    var body: some View {
        let all = Symbols.all(project: doc.url)
        let packs = all.uniqued(by: \.pack).map(\.pack)
        let activePack = packs.contains(pack) ? pack : (packs.first ?? "")
        let symbols = all.filter { $0.pack == activePack }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button(action: back) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                        Text("Layer").font(UI.small)
                    }
                    .foregroundStyle(UI.label2)
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                Spacer()
                SmallCapsLabel("Symbol")
            }
            .padding(.horizontal, 4)
            let rep = doc.selectedRepeater
            let modes = rep != nil ? ["Layer", "Crowd", "To \(rep!)"] : ["Layer", "Crowd"]
            SegmentedChoice(
                value: modes[min(mode, modes.count - 1)],
                options: modes
            ) { picked in
                mode = modes.firstIndex(of: picked) ?? 0
            }
            if packs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(packs, id: \.self) { p in
                            let on = p == activePack
                            Button {
                                pack = p
                            } label: {
                                Text(p.capitalized).font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                    .outlinedChip(hover: false, on: on, padding: 7, height: 20, cornerRadius: 5)
                            }
                            .buttonStyle(.plain).cursor(.pointingHand)
                        }
                    }
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(symbols, id: \.id) { s in
                        PopoverMenuRow(
                            title: s.name,
                            image: SymbolMenuIcon.image(s.id, project: doc.url)
                        ) {
                            switch mode {
                            case 1: doc.addRepeater(symbol: s.id)
                            case 2: doc.useSymbolInSelectedRepeater(s.id)
                            default: doc.addSymbolLayer(s.id)
                            }
                            close()
                        }
                    }
                }
            }
            .frame(height: 210)
        }
        .padding(8)
        .frame(width: 240)
    }
}

/// Small template images of symbol outlines for menus.
@MainActor enum SymbolMenuIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ id: String, project: URL?, size: CGFloat = 16) -> NSImage? {
        let key = (project?.path ?? "") + "|" + id
        if let c = cache[key] { return c }
        guard let (cg, evenOdd) = SymbolPreviewCache.path(id, project: project) else { return nil }
        let b = cg.boundingBoxOfPath
        guard b.width > 0, b.height > 0 else { return nil }
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = min(r.width / b.width, r.height / b.height) * 0.9
            // Preview paths are y-up (SymbolThumb flips them), which matches AppKit's unflipped context.
            ctx.translateBy(x: r.midX, y: r.midY)
            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: -b.midX, y: -b.midY)
            ctx.addPath(cg)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath(using: evenOdd ? .evenOdd : .winding)
            return true
        }
        img.isTemplate = true
        cache[key] = img
        return img
    }
}
