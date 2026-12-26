import AppKit
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import ArclightCore
@testable import ArclightEditor

@MainActor @Suite(.serialized)
struct ChatContentTests {
    private func png(_ width: Int) throws -> Data {
        let image = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for x in 0..<width { image.setColor(.red, atX: x, y: 0) }
        return try #require(image.representation(using: .png, properties: [:]))
    }

    @Test func changingImageForTheSameItemRefreshesThePreview() throws {
        var item = ChatItem(kind: .tool, text: "")
        item.image = try png(4)
        let first = try #require(ChatImageCache.image(item))
        #expect(first.representations.first?.pixelsWide == 4)
        #expect(ChatImageCache.image(item) === first)
        item.image = try png(8)
        #expect(ChatImageCache.image(item)?.representations.first?.pixelsWide == 8)
        item.image = Data([1, 2, 3])
        #expect(ChatImageCache.image(item) == nil)
    }

    @Test func paragraphTextCannotImpersonateTwoCachedBlocks() {
        let prefix = UUID().uuidString
        let first = ChatMarkdown.proseAttributedString([.paragraph(prefix + "\u{1e}p:second")], live: false)
        let next = ChatMarkdown.proseAttributedString([.paragraph(prefix), .paragraph("second")], live: false)
        #expect(next.string == prefix + "\n\nsecond")
        #expect(first.string != next.string)
    }

    @Test func indentedOpenFenceKeepsBlankLinesDuringStreaming() {
        let fence = String(repeating: "\u{00a0}", count: 2) + String(repeating: "\u{60}", count: 3)
        let text = "Intro\n\n" + fence + "swift\nlet x = 1\n\nlet y = 2\n\n" + fence + "\n\nDone"
        for index in text.indices {
            let prefix = String(text[..<index])
            #expect(ChatMarkdown.cachedBlocks(prefix, live: true) == ChatMarkdown.blocks(prefix))
        }
    }

    @Test func droppedImagesKeepSelectionOrderAcrossAsynchronousReads() async throws {
        let providers = try [4, 8, 12].map { width in
            let provider = NSItemProvider()
            let payload = try png(width)
            provider.registerDataRepresentation(forTypeIdentifier: UTType.image.identifier, visibility: .all) { done in
                DispatchQueue.global().asyncAfter(deadline: .now() + Double(12 - width) * 0.02) {
                    done(payload, nil)
                }
                return nil
            }
            return provider
        }
        let images: [Data] = await withCheckedContinuation { continuation in
            DropReader.load(providers, includeImages: true) { _, images in continuation.resume(returning: images) }
        }
        #expect(images.compactMap { NSBitmapImageRep(data: $0)?.pixelsWide } == [4, 8, 12])
    }

    @Test func fileDropsSkipNonFilesAndKeepDuplicates() async throws {
        let project = try TempProject("drop-test")
        defer { project.remove() }
        let a = project.url.appendingPathComponent("a.txt")
        let b = project.url.appendingPathComponent("b.txt")
        try Data([1]).write(to: a)
        try Data([2]).write(to: b)
        let urls = [b, a, b]
        for includeImages in [false, true] {
            var providers = urls.map { NSItemProvider(object: $0 as NSURL) }
            providers.insert(NSItemProvider(object: NSString(string: "unsupported")), at: 1)
            let result: ([URL], [Data]) = await withCheckedContinuation { continuation in
                DropReader.load(providers, includeImages: includeImages) { files, images in
                    continuation.resume(returning: (files, images))
                }
            }
            #expect(result.0.map(\.path) == urls.map(\.path))
            #expect(result.1.isEmpty)
        }
    }
}
