import ArclightCore
import SwiftUI

struct ReferencesSection: View {
    let doc: EditorDocument
    let thumbnail: ArclightCore.Thumbnail
    @State private var link = ""
    @State private var analyzing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SmallCapsLabel("References")
                Spacer()
                Button {
                    if let u = FilePicker.files([.image]).first { doc.addReference(u.path) }
                } label: {
                    Image(systemName: "plus").font(.system(size: 10.5, weight: .medium)).foregroundStyle(UI.dim)
                }
                .buttonStyle(.plain).help("Add a reference picture").cursor(.pointingHand)
            }
            ThemedTextField(placeholder: "Paste a YouTube link…", text: $link) {
                if !link.isEmpty { doc.addReference(link); link = "" }
            }
            let refs = thumbnail.references ?? []
            if refs.isEmpty {
                Text("Thumbnails you like, to study their layout and colours (the AI can too). Never exported.")
                    .font(UI.small).foregroundStyle(UI.faint).fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                ForEach(refs, id: \.self) { r in
                    Button {
                        analyzing = r
                    } label: {
                        ReferenceThumb(url: doc.assets.appendingPathComponent(r))
                    }
                    .buttonStyle(.plain).cursor(.pointingHand)
                    .fastPopover(
                        isPresented: Binding(get: { analyzing == r }, set: { if !$0 { analyzing = nil } }),
                        edge: .trailing, align: .leading
                    ) {
                        ReferenceReportView(doc: doc, asset: r)
                    }
                    .contextMenu {
                        Button("Analyse") { analyzing = r }
                        Button("Remove") { doc.removeReference(r) }
                    }
                    .help("Click to analyse layout and colours")
                }
            }
        }
        .padding(.vertical, 8)
    }
}

private struct ReferenceThumb: View {
    let url: URL
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else {
                UI.raised
            }
        }
        .task(id: url) {
            let u = url
            image = await Task.detached(priority: .utility) { try? ImageData.load(u) }.value
        }
        .frame(height: 48).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.border)).cursor(.pointingHand)
    }
}

private struct ReferenceReportView: View {
    let doc: EditorDocument
    let asset: String
    @State private var report: ReferenceAnalyzer.Report?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(asset).font(UI.monoSmall).foregroundStyle(UI.dim)
            if let r = report {
                HStack(spacing: 4) {
                    ForEach(Array(zip(r.palette, r.shares)), id: \.0) { c, share in
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3).fill(Color(arclight: .string(c)) ?? .gray).frame(
                                width: 40, height: 28)
                            Text("\(Int(share * 100))%").font(UI.monoSmall).foregroundStyle(UI.faint)
                        }
                    }
                }
                Text("\(r.tone.capitalized), contrast \(String(format: "%.1f", r.contrast)):1").font(UI.small)
                    .foregroundStyle(UI.label2)
                ForEach(r.layout, id: \.self) {
                    Text("• " + $0).font(UI.small).foregroundStyle(UI.text).fixedSize(horizontal: false, vertical: true)
                }
                Button("Use These Colours on This Page") { doc.applyPalette(r) }.buttonStyle(
                    PillButtonStyle(primary: true))
                Text("Follow the structure, not the artwork: use your own photos and words.").font(UI.small)
                    .foregroundStyle(UI.faint)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14).frame(width: 300)
        .task {
            let url = doc.assets.appendingPathComponent(asset)
            report = await Task.detached { (try? ImageData.load(url)).map(ReferenceAnalyzer.analyze) }.value
        }
    }
}
