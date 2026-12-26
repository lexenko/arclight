import AppKit
import SwiftUI
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized) struct SidebarSwitchTests {
    @Observable final class Selection { var second = false }
    private struct Pages: View {
        let selection: Selection
        var body: some View {
            TabPage(selection: selection.second) {
                Color(nsColor: selection.second ? .blue : .red)
            }.frame(width: 96, height: 56)
        }
    }

    @Test func pageSwitchNeverBlendsTheOutgoingAndIncomingContent() async throws {
        _ = NSApplication.shared
        let w = Offscreen.window(NSSize(width: 96, height: 56))
        defer { w.close() }
        // Solid pages expose a crossfade or an empty frame without relying
        // on fonts, a specific theme, or the selection indicator's position.
        let selection = Selection()
        let host = Offscreen.host(Pages(selection: selection), in: w)
        w.orderFrontRegardless()
        func center() throws -> NSColor {
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            return try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        }
        try await Task.sleep(for: .milliseconds(50))
        var previous = try center()
        for second in [true, false] {
            selection.second = second
            var frames: [NSColor] = []
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(20))
                frames.append(try center())
            }
            try await Task.sleep(for: .milliseconds(250))
            let settled = try center()
            #expect(previous != settled)
            #expect(frames.allSatisfy { $0 == settled })
            previous = settled
        }
    }

    @Test(.requiresMetal) func firstAssetPageUsesCachedImagesAndRefreshRecognizesReplacements() async throws {
        var scene = ArclightCore.Scene(id: "first")
        scene.nodes = [Node(id: "art", type: "image", props: ["src": .value("image.png")])]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        let url = doc.assets.appendingPathComponent("image.png")
        let unused = doc.assets.appendingPathComponent("unused.png")
        let png = try #require(ImageData.png(FakeProvider().solid(32, 16, 1, 0, 0)))
        try png.write(to: url)
        try png.write(to: unused)
        await BrowserAssets.prepare(for: doc)
        let cached = try #require(doc.browserAssets)
        #expect(cached.used.contains("image.png"))
        #expect(!cached.used.contains("unused.png"))
        let first = try #require(cached.images.first { $0.url.lastPathComponent == "image.png" })
        let other = try #require(cached.images.first { $0.url.lastPathComponent == "unused.png" })
        #expect(LibraryThumbs.shared.cached(first.key) != nil)
        #expect(LibraryThumbs.shared.cached(other.key) == nil)

        try FileManager.default.removeItem(at: unused)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: url.path)
        let refreshed = await BrowserAssets.load(MediaSnapshot(doc))
        #expect(refreshed.images.count == 1)
        #expect(refreshed.images.first?.key != first.key)
        #expect(refreshed.used == cached.used)
    }
}
