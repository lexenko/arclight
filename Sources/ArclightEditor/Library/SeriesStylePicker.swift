import ArclightCore
import SwiftUI

struct SeriesStylePicker: View {
    @Binding var style: StyleProfile?
    @State private var styles: [StyleProfile] = []
    @State private var stylePopover = false

    var body: some View {
        FieldButton(
            spacing: 6, height: 28,
            action: {
                styles = StyleLibrary.all()
                stylePopover.toggle()
            }
        ) {
            if let style { StyleSwatch(style: style) }
            Text(style?.name ?? "None").font(UI.font).foregroundStyle(UI.text).lineLimit(1)
        }
        .fastPopover(isPresented: $stylePopover, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 4) {
                OptionRow(title: "None", on: style == nil) {
                    style = nil
                    stylePopover = false
                }
                if styles.isEmpty {
                    Text(
                        "In an existing project, go to Chat → … → Visual style → Save as style to reuse a frame and its theme."
                    )
                    .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true).padding(6)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(styles) { item in
                                OptionRow(
                                    title: item.name, detail: item.summary.isEmpty ? item.medium : item.summary,
                                    on: style?.id == item.id, swatch: item
                                ) {
                                    style = item
                                    stylePopover = false
                                }
                            }
                        }
                    }.frame(height: min(CGFloat(styles.count) * 54, 216))
                }
            }.padding(6).frame(width: 286)
        }
    }
}

struct StyleSwatch: View {
    let style: StyleProfile
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
            } else {
                Image(systemName: "paintpalette").foregroundStyle(UI.dim)
            }
        }
        .frame(width: 34, height: 19).background(UI.raised)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .task(id: style.id) {
            thumbnail = nil
            guard let first = style.references.first, let name = try? SafeName.component(first, what: "reference asset")
            else { return }
            let url = StyleLibrary.referenceDir(for: style.id).appendingPathComponent(name)
            let result = await LibraryThumbs.asset(url)
            if !Task.isCancelled { thumbnail = result }
        }
    }
}
