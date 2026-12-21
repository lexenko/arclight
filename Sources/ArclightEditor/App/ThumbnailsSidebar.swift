import AppKit
import ArclightCore
import SwiftUI

struct ThumbnailsSidebar: View {
    let doc: EditorDocument
    private struct Deletion {
        let page: ArclightCore.Thumbnail
        let board: Artboard?
        var name: String { board.map { $0.name ?? $0.id } ?? page.name ?? page.id }
    }
    @State private var pendingDeletion: Deletion?
    @State private var hover: String?
    @State private var renaming: String?
    @Namespace private var ns

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Thumbnails", trailing: AnyView(NewThumbnailMenu(doc: doc)))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(doc.thumbnails, id: \.id) { p in page(p).transition(Motion.row) }
                }
                .padding(.horizontal, 6).padding(.bottom, 10)
                .animation(Motion.snappy, value: doc.target)
                .animation(Motion.snappy, value: doc.thumbnails.map(\.id))
                if let p = doc.openThumbnail {
                    ThemeLinkRow(doc: doc, thumbnail: p).padding(.horizontal, 12)
                    ReferencesSection(doc: doc, thumbnail: p).padding(.horizontal, 12)
                }
                if doc.thumbnails.count == 1 && (doc.thumbnails.first?.artboards.count ?? 0) == 1 {
                    Text(
                        "Add variants for A/B tests or a Shorts cover with + on the page. Ask the AI to make a thumbnail: it can create and edit thumbnails too."
                    )
                    .font(UI.small).foregroundStyle(UI.faint).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.top, 10)
                }
            }
        }
        .background(UI.panel)
        .confirmationDialog(
            "Delete “\(pendingDeletion?.name ?? "")”?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible, presenting: pendingDeletion
        ) { item in
            Button(item.board == nil ? "Delete Page" : "Delete Artboard", role: .destructive) {
                guard doc.store.thumbnails[item.page.id] == item.page else {
                    doc.flash("Page changed. Review it before deleting."); return
                }
                if let board = item.board {
                    doc.deleteArtboard(board.id, in: item.page.id)
                } else {
                    doc.deleteThumbnail(item.page.id)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(
                item.board == nil
                    ? "This removes all artboards on page \(item.page.id)."
                    : "This removes the artboard from page \(item.page.id).")
        }
    }

    private func page(_ p: ArclightCore.Thumbnail) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.stack").font(.system(size: 10.5)).foregroundStyle(UI.dim)
                if renaming == "page:" + p.id {
                    RenameField(initial: p.name ?? p.id, placeholder: "Thumbnail name") { n in
                        renaming = nil
                        if let n, n != (p.name ?? p.id) { doc.renameThumbnail(p.id, n) }
                    }
                } else {
                    Text(p.name ?? p.id).font(.system(size: 12, weight: .semibold)).foregroundStyle(UI.label2)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                AddArtboardMenu(doc: doc, thumbnail: p.id)
            }
            .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 3)
            .contentShape(Rectangle())
            .onClick { count in if count >= 2 { renaming = "page:" + p.id } }
            .contextMenu {
                Button("Rename") { renaming = "page:" + p.id }
                Button("Duplicate Page") { doc.duplicateThumbnail(p.id) }
                Divider()
                Button("Delete Page…") { pendingDeletion = Deletion(page: p, board: nil) }
            }
            ForEach(p.artboards, id: \.id) { a in row(p, a) }
        }
    }

    @ViewBuilder private func row(_ p: ArclightCore.Thumbnail, _ a: Artboard) -> some View {
        let key = p.id + "/" + a.id
        let selected = doc.target == .artboard(thumbnail: p.id, artboard: a.id)
        let shown = selected ? doc.scene : a.asScene(thumbnail: p.id, rev: p.rev)
        HStack(spacing: 8) {
            SceneThumb(doc: doc, scene: shown)
                .frame(width: 56, height: 56 * CGFloat(min(1.25, Double(a.height) / Double(max(a.width, 1)))))
                .opacity(selected ? 1 : 0.85)
            VStack(alignment: .leading, spacing: 2) {
                if renaming == key {
                    RenameField(initial: a.name ?? a.id, placeholder: "Artboard name") { n in
                        renaming = nil
                        if let n, n != (a.name ?? a.id) { doc.renameArtboard(a.id, in: p.id, n) }
                    }
                } else {
                    Text(a.name ?? a.id).font(UI.font).foregroundStyle(UI.text).lineLimit(1)
                }
                Text("\(String(a.width))×\(String(a.height)) · \(a.nodes.count) layers").font(UI.monoSmall)
                    .foregroundStyle(UI.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 6).fill(UI.selected).matchedGeometryEffect(id: "selected", in: ns)
            } else if hover == key {
                RoundedRectangle(cornerRadius: 6).fill(UI.hover)
            }
        }
        .hitArea()
        .onHover { h in hover = h ? key : nil }
        .cursor(.pointingHand)
        .onClick(enabled: renaming != key) { count in
            if count >= 2 {
                renaming = key
            } else if !selected {
                endEditing(); doc.open(thumbnail: p.id, artboard: a.id)
            }
        }
        .help("Click to open · double-click to rename · right-click for more")
        .contextMenu {
            Button("Rename") { renaming = key }
            Button("Duplicate as Variant") { doc.duplicateArtboard(a.id, in: p.id) }
            Menu("Resize") {
                ForEach(ArtboardPresets.all, id: \.self) { pr in
                    Button(pr.title + (pr.size == a.size ? "  ✓" : "")) {
                        doc.applyPage(
                            p.id,
                            [
                                [
                                    "op": "artboard_set", "id": .string(a.id),
                                    "size": .array(pr.size.map { .number(Double($0)) }),
                                ]
                            ],
                            summary: "resize \(a.id)")
                    }
                }
            }
            Divider()
            Button("Delete Artboard…") { pendingDeletion = Deletion(page: p, board: a) }.disabled(p.artboards.count < 2)
        }
    }
}

private struct AddArtboardMenu: View {
    let doc: EditorDocument
    let thumbnail: String
    @State private var popover = false
    @State private var hover = false
    @State private var pickScene = false

    var body: some View {
        Button {
            pickScene = false
            popover.toggle()
        } label: {
            Image(systemName: "plus").font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(hover || popover ? UI.hover : .clear))
                .hitArea()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help("Add an artboard (thumbnail, Shorts cover, square…)").cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .leading) {
            if pickScene {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        pickScene = false
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold))
                            Text("Snapshot of Scene").font(UI.small.weight(.semibold))
                        }
                        .foregroundStyle(UI.label2).padding(.horizontal, 8).padding(.vertical, 4)
                    }
                    .buttonStyle(.plain).cursor(.pointingHand)
                    PopoverMenuDivider()
                    ForEach(doc.store.orderedScenes, id: \.id) { sc in
                        PopoverMenuRow(title: sc.name ?? sc.id, symbol: "film") {
                            popover = false
                            doc.snapshotScene(sc.id)
                        }
                    }
                }
                .padding(6)
                .frame(width: 220)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    PopoverMenuSection("New artboard")
                    ForEach(ArtboardPresets.all, id: \.self) { p in
                        PopoverMenuRow(title: p.title) {
                            popover = false
                            doc.addArtboard(preset: p, to: thumbnail)
                        }
                    }
                    PopoverMenuRow(title: "From Template…", symbol: "square.stack.3d.up") {
                        popover = false
                        if doc.target.thumbnailId != thumbnail { doc.open(thumbnail: thumbnail) }
                        LibrarySheets.templates(doc, mode: .newArtboard)
                    }
                    if doc.target.thumbnailId == thumbnail {
                        PopoverMenuDivider()
                        PopoverMenuSection("A/B variants of the open artboard")
                        PopoverMenuRow(title: "2 colour variants") {
                            popover = false; doc.makeVariants(.color)
                        }
                        PopoverMenuRow(title: "2 zoom variants") {
                            popover = false; doc.makeVariants(.zoom)
                        }
                        PopoverMenuRow(title: "2 background variants") {
                            popover = false; doc.makeVariants(.background)
                        }
                        PopoverMenuDivider()
                        PopoverMenuSection("Background picture")
                        PopoverMenuRow(title: "Best Frame from a Video…", symbol: "film") {
                            popover = false; doc.frameFromVideo()
                        }
                        if !doc.store.orderedScenes.isEmpty {
                            PopoverMenuRow(title: "Snapshot of a Motion Scene", symbol: "camera", hasSubmenu: true) {
                                pickScene = true
                            }
                        }
                    }
                }
                .padding(6)
                .frame(width: 235)
            }
        }
    }
}

private struct NewThumbnailMenu: View {
    let doc: EditorDocument
    @State private var popover = false
    @State private var hover = false

    var body: some View {
        Button {
            popover.toggle()
        } label: {
            Image(systemName: "plus").font(.system(size: 11, weight: .medium))
                .foregroundStyle(hover || popover ? UI.text : UI.dim)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover || popover ? UI.hover : .clear))
                .hitArea()
        }
        .buttonStyle(.plain).fixedSize().onHover { hover = $0 }
        .help("New thumbnail page (⇧⌘N) or one from a thumbnail template").cursor(.pointingHand)
        .fastPopover(isPresented: $popover, edge: .bottom, align: .trailing) {
            VStack(alignment: .leading, spacing: 2) {
                PopoverMenuRow(title: "New Thumbnail Page", symbol: "plus", trailing: "⇧⌘N") {
                    popover = false
                    doc.newThumbnail()
                }
                PopoverMenuRow(title: "New from Template…", symbol: "square.stack.3d.up") {
                    popover = false
                    LibrarySheets.templates(doc, mode: .newArtboard)
                }
            }
            .padding(6)
            .frame(width: 215)
        }
    }
}

private struct ThemeLinkRow: View {
    let doc: EditorDocument
    let thumbnail: ArclightCore.Thumbnail
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: thumbnail.theme.isDetached ? "link.badge.plus" : "link")
                .font(.system(size: 10.5)).foregroundStyle(UI.dim)
            Text(thumbnail.theme.isDetached ? "Own theme" : "Project theme").font(UI.small).foregroundStyle(UI.label2)
            Spacer(minLength: 0)
            Button(thumbnail.theme.isDetached ? "Link to project" : "Detach") {
                if thumbnail.theme.isDetached { doc.relinkTheme() } else { doc.detachTheme() }
            }
            .buttonStyle(PillButtonStyle()).controlSize(.small)
            .help(
                thumbnail.theme.isDetached
                    ? "Use the project theme again (this page's own colours and fonts are replaced)"
                    : "Give this page its own colours and fonts; project theme changes stop reaching it")
        }
        .padding(.vertical, 8)
    }
}
