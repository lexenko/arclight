import SwiftUI

enum Shortcuts {
    typealias Group = (group: String, items: [(keys: [String], action: String)])

    static let left: [Group] = [
        (
            "Playback",
            [
                (["Space"], "Play / stop"),
                (["J", "K", "L"], "Shuttle back / stop / forward"),
                (["L", "L"], "Faster: 2× · 4× · 8×"),
                (["←", "→"], "Previous / next frame"),
                (["⇧←", "⇧→"], "Back / forward one second"),
                (["↑", "↓"], "Previous / next keyframe or edit"),
                (["Home", "End"], "Start / end"),
                (["↑", "↓"], "Project view · previous / next cut"),
                (["I", "O"], "Project view · loop range (⌥X clears)"),
                (["↩", "Esc"], "Project view · edit here / go back"),
                (["⌥←", "⌥→"], "Selected sound · shift 1 frame (⇧ for 6)"),
            ]
        ),
        (
            "Timeline",
            [
                (["⌥", "scroll"], "Zoom at pointer (or pinch)"),
                (["⇧", "scroll"], "Pan (or swipe sideways) — keeps going past END"),
                (["⌘=", "⌘−"], "Zoom in / out"),
                (["⇧Z"], "Zoom to fit"),
                (["N"], "Snapping on / off"),
                (["M"], "Add marker at playhead (double-click to rename)"),
                (["⌘L"], "Loop on / off"),
                (["⌥ drag ruler"], "Set work area (⌥ click clears)"),
                (["drag bar edge"], "Trim start / end without moving content"),
                (["⇧ click ◆", "⌥ drag"], "Select keyframes · box-select"),
                (["⌫", "⌥←", "⌥→"], "Delete / nudge selected keyframes"),
                (["drag END"], "Change scene duration (snaps to keys and markers)"),
                (["past END"], "Hatched, not rendered; the viewer shows the last frame"),
                (["key past END"], "Setting a key / layer start there extends the scene"),
                (["drag layer row"], "Reorder · drop on a group's middle to put it inside"),
            ]
        ),
        (
            "View",
            [
                (["pinch", "⌘ scroll"], "Zoom the canvas at the pointer"),
                (["scroll", "space drag"], "Pan the canvas"),
                (["⌥ drag", "⌥ scroll"], "Orbit / dolly the 3D camera"),
                (["P"], "Cinema viewer (full screen)"),
                (["⌘F"], "Viewer only"),
                (["⌘0"], "Fit canvas in viewer"),
            ]
        ),
    ]

    static let right: [Group] = [
        (
            "Editing",
            [
                (["⌘Z", "⇧⌘Z"], "Undo / redo"),
                (["⌘C", "⌘X", "⌘V"], "Copy / cut / paste layers"),
                (["⌘D"], "Duplicate layer"),
                (["⌘G", "⇧⌘G"], "Group / ungroup selected layers"),
                (["⌘ click", "⇧ click"], "Add to selection / select a range"),
                (["⌫"], "Delete layer"),
                (["D"], "Enable / disable layer"),
                (["I", "O"], "Set layer in / out at playhead"),
                (["⌥X"], "Clear in / out"),
                (["⌥↑", "⌥↓"], "Move layer up / down"),
                (["Esc", "⇧⌘A"], "Leave field · deselect"),
                (["double-click"], "Edit text on canvas"),
                (["⌥ click"], "Select a full-frame background layer"),
                (["⌘←", "⌘→", "⌘↑", "⌘↓"], "Nudge selected layers 1 px (⇧ = 10 px)"),
                (["⇧ click", "drag"], "Canvas: add to selection · marquee select"),
                (["⇧ scale", "⇧ rotate"], "Uniform scale · 15° steps"),
                (["⌥ drag ✛"], "Move the anchor point only"),
                (["hold ⌘"], "Drag without snapping"),
            ]
        ),
        (
            "Project",
            [
                (["⌘S"], "Save now (autosave is on)"),
                (["⌘E"], "Export"),
                (["⌘,"], "Settings · canvas size · fps"),
                (["⇧⌘N"], "New scene"),
                (["⌥⌘N"], "New scene from template"),
                (["⌥⇧⌘S"], "Save scene as template"),
                (["⇧⌘I"], "Import assets"),
                (["⇧⌘H"], "Back to projects"),
                (["⌘?"], "This list"),
            ]
        ),
        (
            "AI & panels",
            [
                (["⌘3"], "Toggle Sound Studio (⌘1 returns to Motion)"),
                (["I", "O"], "Sound Studio · mark passage in / out (⌥X clears)"),
                (["⇧ drag"], "Sound Studio · select a passage on the ruler or tracks"),
                (["⌘[", "⌘]"], "Sound Studio · previous / next visible clip"),
                (["⌥↩"], "Sound Studio · audition or stop the selected clip"),
                (["⇧R"], "Direct a Moment · review a layer or Foley passage"),
                (["⌘↩"], "Direct a Moment · request a preview"),
                (["⇧⌘↩"], "Apply the reviewed revision"),
                (["⇧⌘B"], "Switch Before / Proposed or Sound Studio A / B"),
                (["⌥⌘L"], "Show / hide the left sidebar"),
                (["⌥⌘T"], "Show / hide the timeline"),
                (["⌥⌘I"], "Show / hide the properties inspector / Mix Console"),
                (["⌥⌘A"], "Show / hide the AI panel (chat & activity)"),
                (["click name"], "Rename project or scene · ↩ or click away saves · Esc cancels"),
            ]
        ),
    ]
}

extension Shortcuts {
    static let thumbnailLeft: [Group] = [
        (
            "Tools",
            [
                (["V"], "Move / select"),
                (["M"], "Marquee — select an area for generative fill"),
                (["W"], "Select subject of the selected picture (on-device)"),
                (["T"], "Text — click to place"),
                (["R", "O", "L"], "Rectangle · ellipse · line — drag to draw (⇧ = square / circle)"),
                (["⇧⌘K"], "Place image"),
                (["H", "space drag"], "Hand: pan the board"),
                (["Z", "⌥ click"], "Zoom in · out"),
                (["A", "F"], "New artboard like this one, to the right"),
                (["Esc"], "Back to Move · deselect"),
            ]
        ),
        (
            "View",
            [
                (["⇧0"], "Zoom to 100%"),
                (["⇧1"], "Zoom to fit all artboards"),
                (["⇧2"], "Zoom to the open artboard"),
                (["⌘=", "⌘−"], "Zoom in / out"),
                (["pinch", "⌘ scroll"], "Zoom at the pointer"),
                (["scroll"], "Pan"),
                (["click artboard"], "Edit that artboard (variants, covers)"),
                (["drag artboard name"], "Move the artboard on the board"),
                (["P"], "Full-screen viewer"),
            ]
        ),
    ]

    static let thumbnailRight: [Group] = [
        (
            "Layers",
            [
                (["⌘Z", "⇧⌘Z"], "Undo / redo"),
                (["⌘C", "⌘X", "⌘V"], "Copy / cut / paste layers (also between artboards)"),
                (["⌘D", "⌘J"], "Duplicate"),
                (["⌘G", "⇧⌘G"], "Group / ungroup"),
                (["⌘]", "⌘["], "Bring forward / send backward"),
                (["⌥⌘]", "⌥⌘["], "Bring to front / send to back"),
                (["⇧⌘H"], "Show / hide layer"),
                (["⇧⌘L"], "Lock / unlock layer"),
                (["←", "→", "↑", "↓"], "Nudge 1 px (⇧ = 10 px)"),
                (["⌫"], "Delete"),
                (["double-click"], "Edit text on canvas"),
                (["⇧ scale", "⇧ rotate"], "Uniform scale · 15° steps"),
            ]
        ),
        (
            "AI",
            [
                (["⌥⌘B"], "Remove background (on-device, free)"),
                (["⇧⌘F"], "Generative fill on the marquee (fal.ai key)"),
                (["⌘K"], "Generate an image from a prompt (fal.ai key)"),
                (["Esc"], "Close the prompt · clear the marquee"),
            ]
        ),
        (
            "Project",
            [
                (["⌘1", "⌘2"], "Motion / \(Workspace.thumbnail.title)"),
                (["⇧⌘N"], "New thumbnail page"),
                (["⇧⌘H (Motion)"], "Back to projects — in Thumbnails it hides the layer"),
                (["⌘E"], "Export thumbnails"),
                (["⌘S"], "Save now (autosave is on)"),
                (["⌥⌘A"], "Show / hide the AI panel"),
                (["⌘?"], "This list"),
            ]
        ),
    ]
}

extension Shortcuts {
    static func search(_ query: String, in groups: [Group]) -> [Group] {
        let aliases = [
            "cmd": "⌘", "command": "⌘", "shift": "⇧", "option": "⌥", "opt": "⌥", "alt": "⌥", "ctrl": "⌃",
            "control": "⌃", "left": "←", "right": "→", "up": "↑", "down": "↓", "delete": "⌫", "minus": "−", "-": "−",
            "plus": "=",
        ]
        let words = query.lowercased().split { $0.isWhitespace || $0 == "+" }.map(String.init)
        guard !words.isEmpty else { return groups }
        let modifiers = "⌘⇧⌥⌃"
        let keys: String = words.map { aliases[$0] ?? $0 }.joined()
        let mods = keys.filter { modifiers.contains($0) }
        let key = keys.filter { !modifiers.contains($0) }
        var results: [Group] = []
        for group in groups {
            var matched: Group = (group.group, [])
            for item in group.items {
                let labels = (group.group + " " + item.action).lowercased()
                if mods.isEmpty && words.allSatisfy({ labels.contains($0) && $0.count > 1 }) {
                    matched.items.append(item)
                    continue
                }
                for value in item.keys {
                    let lowered = value.lowercased()
                    let base: String = lowered.filter { !modifiers.contains($0) && !$0.isWhitespace }
                    guard mods.allSatisfy({ lowered.contains($0) }) else { continue }
                    if key.isEmpty || base == key || (key.count > 1 && base.contains(key)) {
                        matched.items.append(item)
                        break
                    }
                }
            }
            if !matched.items.isEmpty { results.append(matched) }
        }
        return results
    }
}

struct ShortcutsSheet: View {
    @State private var query = ""
    @Binding var isPresented: Bool
    var thumbnail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Keyboard shortcuts").font(.system(size: 15, weight: .semibold)).foregroundStyle(UI.text)
                Spacer()
                Text(
                    thumbnail
                        ? "\(Workspace.thumbnail.title) · based on Figma & Photoshop"
                        : "Motion · based on DaVinci Resolve"
                )
                .font(UI.small).foregroundStyle(UI.dim)
            }
            .padding(.horizontal, 24).padding(.top, 18)
            EditorSearchField(placeholder: "Search actions, categories or keys", autofocus: true, query: $query)
                .padding(.horizontal, 24).padding(.vertical, 12)
            Hairline()
            ScrollView {
                let left = thumbnail ? Shortcuts.thumbnailLeft : Shortcuts.left
                let right = thumbnail ? Shortcuts.thumbnailRight : Shortcuts.right
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(alignment: .top, spacing: 36) {
                        column(left)
                        column(right)
                    }.padding(24)
                } else {
                    let results = Shortcuts.search(query, in: left + right)
                    if results.isEmpty {
                        Text("No matching shortcuts").font(UI.font).foregroundStyle(UI.dim).padding(32)
                    } else {
                        column(results).padding(24)
                    }
                }
            }.id(query)
            Hairline()
            HStack {
                Spacer()
                Button("Done") { isPresented = false }.buttonStyle(PillButtonStyle(primary: true)).keyboardShortcut(
                    .defaultAction)
            }
            .padding(16)
        }
        .frame(width: 860, height: 600).background(UI.panel)
        .themedRoot()
    }

    private func column(_ groups: [Shortcuts.Group]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(groups, id: \.group) { g in
                VStack(alignment: .leading, spacing: 8) {
                    SmallCapsLabel(g.group)
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                        ForEach(Array(g.items.enumerated()), id: \.offset) { _, it in
                            GridRow {
                                HStack(spacing: 4) {
                                    ForEach(Array(it.keys.enumerated()), id: \.offset) { _, key in Keycap(text: key) }
                                }
                                .frame(width: 150, alignment: .leading)
                                Text(it.action).font(UI.font).foregroundStyle(UI.label2).lineLimit(nil).fixedSize(
                                    horizontal: false, vertical: true
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct Keycap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(UI.text)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(UI.raised))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.fieldBorder))
            .fixedSize()
    }
}
