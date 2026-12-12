import AppKit
import ArclightCore
import SwiftUI

@MainActor final class LayerThumbs {
    static let shared = LayerThumbs()
    private static let bucket = 0.5
    static let size = CGSize(width: 48, height: 27)

    private let cache = NSCache<NSString, CGImage>()
    private init() { cache.countLimit = 600 }

    fileprivate static func key(_ doc: EditorDocument, _ id: String, time: Double) -> String {
        "\(doc.url.path)|\(doc.scene.id)|\(doc.scene.rev)|\(id)|\(bucketTime(doc, id, time))"
    }

    private static func bucketTime(_ doc: EditorDocument, _ id: String, _ time: Double) -> Double {
        let b = (time / bucket).rounded(.down) * bucket
        guard let n = doc.scene.node(id) else { return b }
        let st = n.start ?? 0, en = max(n.end ?? doc.scene.duration, st)
        if b < st || b >= en { return (st + en) / 2 }
        return b
    }

    fileprivate func cached(_ key: String) -> CGImage? { cache.object(forKey: key as NSString) }

    func render(_ doc: EditorDocument, id: String, time: Double, key: String) async -> CGImage? {
        if let c = cached(key) { return c }
        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled else { return nil }
        if let c = cached(key) { return c }
        let t = Self.bucketTime(doc, id, time)
        guard
            let img = await ThumbWorker.shared.layer(
                id, of: doc.scene, project: doc.project, assets: doc.assets, time: t, width: Int(Self.size.width * 2))
        else { return nil }
        cache.setObject(img, forKey: key as NSString)
        return img
    }
}

struct LayerThumbnail: View {
    let doc: EditorDocument
    let id: String
    let time: Double
    @State private var image: CGImage?

    var body: some View {
        let key = LayerThumbs.key(doc, id, time: time)
        ZStack {
            Checker()
            if let image = LayerThumbs.shared.cached(key) ?? image {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit).blendMode(.screen)
            }
        }
        .compositingGroup()
        .frame(width: LayerThumbs.size.width, height: LayerThumbs.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(UI.border, lineWidth: 1))
        .task(id: key) {
            if let img = await LayerThumbs.shared.render(doc, id: id, time: time, key: key) { image = img }
        }
    }
}
