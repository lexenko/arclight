import AppKit
import UniformTypeIdentifiers
import os

/// Providers complete independently. Collect by source index so the canvas
/// and Chat both receive the original selection order within each group.
enum DropReader {
    private enum Item: Sendable {
        case file(URL)
        case image(Data)
    }

    static func load(
        _ providers: [NSItemProvider], includeImages: Bool, done: @escaping ([URL], [Data]) -> Void
    ) {
        let group = DispatchGroup()
        let items = OSAllocatedUnfairLock(initialState: [Int: Item]())
        for (index, provider) in providers.enumerated() {
            let isFile =
                includeImages
                ? provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                : provider.canLoadObject(ofClass: URL.self)
            if isFile {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    defer { group.leave() }
                    guard let url, url.isFileURL else { return }
                    items.withLock { $0[index] = .file(url) }
                }
            } else if includeImages {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let rep = NSBitmapImageRep(data: data),
                        let png = rep.representation(using: .png, properties: [:])
                    else { return }
                    items.withLock { $0[index] = .image(png) }
                }
            }
        }
        let indices = providers.indices
        group.notify(queue: .main) {
            let loaded = items.withLock { $0 }
            var files: [URL] = [], images: [Data] = []
            for index in indices {
                switch loaded[index] {
                case .file(let url): files.append(url)
                case .image(let png): images.append(png)
                case nil: break
                }
            }
            done(files, images)
        }
    }
}
