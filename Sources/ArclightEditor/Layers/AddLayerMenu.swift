import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

/// "+ Layer": every kind of layer, placed for the current canvas (centred, sized relative to it).
/// New layers start at the playhead.
struct AddLayerMenu: View {
    let doc: EditorDocument
    @State private var popover = PopoverToggle()
    @State private var showSymbols = false
    @State private var hover = false

    var body: some View {
        Button {
            showSymbols = false
            popover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus").font(.system(size: 10.5, weight: .semibold))
                Text("Layer").font(UI.small)
            }
            .outlinedChip(hover: hover || popover.isPresented, padding: 8, height: 22, cornerRadius: 5)
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }.cursor(.pointingHand)
        .help("Add a layer at the playhead: text, shapes, a symbol, an image, a 3D crowd, audio or a template")
        .fastPopover(isPresented: $popover.presented, edge: .bottom, align: .leading) {
            if showSymbols {
                SymbolsPickerPage(
                    doc: doc,
                    back: { showSymbols = false },
                    close: { popover.dismiss(); showSymbols = false }
                )
            } else {
                mainList
            }
        }
    }

    private var mainList: some View {
        let c = doc.canvasSize
        let cx = JSONValue.number((c.width / 2).rounded()), cy = JSONValue.number((c.height / 2).rounded())
        let m = Double(min(c.width, c.height))
        let pad = JSONValue.number((m / 9).rounded())
        return VStack(alignment: .leading, spacing: 2) {
            PopoverMenuRow(title: "Text", symbol: "textformat") {
                popover.dismiss()
                doc.addNode(
                    "text",
                    props: [
                        "text": "Text", "font": "$display", "size": .number((m / 9).rounded()), "color": "$fg",
                        "x": pad, "y": pad,
                        "reveal": [
                            "by": "char", "stagger": 0.04, "duration": 0.6, "from": ["opacity": 0, "y": 50],
                            "mask": true,
                        ],
                    ])
            }
            PopoverMenuRow(title: "Counter", symbol: "number") {
                popover.dismiss()
                doc.addNode(
                    "text",
                    props: [
                        "text": "{v}%", "font": "$display", "size": .number((m / 4).rounded()), "color": "$fg",
                        "x": pad, "y": pad,
                        "tabular": true, "value": ["k": [[0, 0], [1.5, 45, "outExpo"]]],
                    ])
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Rectangle", symbol: "rectangle") {
                popover.dismiss()
                doc.addNode(
                    "shape",
                    props: [
                        "shape": "rect", "x": cx, "y": cy, "width": .number((m * 0.37).rounded()),
                        "height": .number((m * 0.22).rounded()), "fill": "$fg",
                    ])
            }
            PopoverMenuRow(title: "Ellipse", symbol: "circle") {
                popover.dismiss()
                doc.addNode(
                    "shape",
                    props: [
                        "shape": "ellipse", "x": cx, "y": cy, "width": .number((m * 0.22).rounded()),
                        "height": .number((m * 0.22).rounded()), "fill": "$fg",
                    ])
            }
            PopoverMenuRow(title: "Line", symbol: "line.diagonal") {
                popover.dismiss()
                doc.addNode(
                    "shape",
                    props: [
                        "shape": "line", "x": .number((c.width / 2 - m * 0.18).rounded()), "y": cy,
                        "to": [.number((m * 0.37).rounded()), 0],
                        "strokeWidth": 3, "stroke": "$fg",
                        "trim": ["k": [[0, [0, 0]], [0.8, [0, 1], "inOutCubic"]]],
                    ])
            }
            PopoverMenuRow(title: "Symbol", symbol: "star.square", hasSubmenu: true) {
                showSymbols = true
            }
            PopoverMenuRow(title: "Image…", symbol: "photo") {
                popover.dismiss(); addImage()
            }
            PopoverMenuRow(title: "Group", symbol: "folder") {
                popover.dismiss(); doc.addNode("group", props: ["x": 0, "y": 0])
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Repeater (3D crowd)", symbol: "square.grid.3x3") {
                popover.dismiss(); doc.addRepeater(symbol: "basic/person")
            }
            PopoverMenuRow(title: "Light (3D)", symbol: "light.max") {
                popover.dismiss()
                doc.addNode(
                    "light",
                    props: [
                        "x": 960, "y": 830, "z": 1500,
                        "pool": ["radius": 600, "intensity": 0.2, "softness": 1, "falloff": 2],
                    ])
            }
            PopoverMenuRow(title: "Box (3D)", symbol: "cube") {
                popover.dismiss()
                doc.addNode(
                    "box",
                    props: ["x": 960, "y": 740, "z": 600, "size": [400, 400, 400], "color": "$fg", "shade": 0.35])
            }
            PopoverMenuRow(title: "Model (3D)…", symbol: "arkit") {
                popover.dismiss(); addModel()
            }
            PopoverMenuRow(title: "Room (3D)", symbol: "perspective") {
                popover.dismiss()
                doc.addNode(
                    "box",
                    props: [
                        "x": 960, "y": 540, "z": 1000, "size": [2400, 1200, 2400], "inside": true, "color": "$fg",
                        "shade": 0.45,
                    ], idBase: "room")
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: doc.scene.audio == nil ? "Audio…" : "Replace Audio…", symbol: "waveform") {
                popover.dismiss(); doc.importAudio()
            }
            PopoverMenuRow(title: "Sound Effect…", symbol: "speaker.wave.2") {
                popover.dismiss(); doc.importSound()
            }
            PopoverMenuRow(title: "From Template…", symbol: "square.stack.3d.up") {
                popover.dismiss(); LibrarySheets.templates(doc, mode: .insert)
            }
        }
        .padding(6)
        .frame(width: 224)
    }

    private func addModel() {
        guard let u = FilePicker.files(UTType.models3D).first, let name = try? doc.store.importAsset(from: u) else {
            return
        }
        doc.addNode(
            "model", props: ["src": .string(name), "x": 960, "y": 540, "z": 0, "size": 500, "material": "clay"],
            idBase: "model")
    }

    private func addImage() {
        guard let u = FilePicker.files([.image]).first, let name = try? doc.store.importAsset(from: u) else { return }
        doc.addImageLayer(name)
    }
}
