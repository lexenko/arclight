import Foundation
import Testing

@testable import ArclightCore

@Suite struct SpriteAtlasTests {
    @Test(.requiresMetal) func glyphsContainingSeparatorsCannotMasqueradeAsMultipleItems() throws {
        let renderer = try Renderer()
        let project = Project(name: "key", size: [180, 120])
        func draw(_ items: JSONValue) throws {
            let node = Node(
                id: "r", type: "repeater",
                props: [
                    "x": .value(90), "y": .value(110), "items": .value(items), "cols": .value(1), "rows": .value(1),
                ])
            _ = try renderer.image(scene: Scene(id: "s", nodes: [node]), project: project, assets: nil, time: 0)
        }
        try draw([["glyph": "A;glyph=B"]])
        try draw([["glyph": "A"], ["glyph": "B"]])
        try draw([["glyph": "A;glyph=B"]])
        #expect(renderer.atlases.values.map { $0.cells.count }.sorted() == [1, 2])
    }

    @Test func keyIgnoresFieldOrderAndRetainsTypesAndRasterHeight() throws {
        let a = try #require(SpriteAtlas.CacheKey(items: [["glyph": "B", "width": 8]], height: 64, assets: nil))
        let b = try #require(SpriteAtlas.CacheKey(items: [["width": 8, "glyph": "B"]], height: 64, assets: nil))
        #expect(a == b)
        #expect(a != SpriteAtlas.CacheKey(items: [["glyph": "B", "width": "8"]], height: 64, assets: nil))
        #expect(a != SpriteAtlas.CacheKey(items: [["glyph": "B", "width": 8]], height: 128, assets: nil))
    }

    @Test(.requiresMetal) func malformedAndOversizedItemsDoNotReachIntegerConversionOrTextureAllocation() throws {
        let renderer = try Renderer()
        func atlas(_ item: [String: JSONValue], size: Int = 128) -> SpriteAtlas? {
            SpriteAtlas.build(
                items: [item], rasterHeight: size, device: renderer.device, queue: renderer.queue, assets: nil)
        }
        #expect(atlas(["width": 8, "height": 0]) == nil)
        #expect(atlas(["width": .number(.greatestFiniteMagnitude)]) == nil)
        #expect(atlas(["height": .number(.infinity)]) == nil)
        #expect(atlas(["width": 16384, "height": 128]) == nil)
        #expect(atlas(["glyph": "B"], size: Int.max) == nil)
        #expect(atlas(["shape": "rect", "width": 8, "height": 20]) != nil)
    }
}
