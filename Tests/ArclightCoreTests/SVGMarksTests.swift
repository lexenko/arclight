import AppKit
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct SVGMarksTests {
    @Test func coordinatesSpacingAndDeterminism() throws {
        let untouched = "<svg><style>.a{fill:red}</style><path d='M0 0'/></svg>"
        #expect(try SVGMarks.expand(untouched) == untouched)
        let series = """
            <g><repeat count="3">[{1 + 2*i},{(n-1)*t},{-2*sin(t*pi)},{3/2}]</repeat></g><repeat count='1'>{t}</repeat>
            """
        #expect(try SVGMarks.expand(series) == "<g>[1,0,0,1.5][3,1,-2,1.5][5,2,0,1.5]</g>0")
        let noise = "<repeat count='5'>{rand(i+42)} </repeat>"
        let values = try SVGMarks.expand(noise)
        #expect(try SVGMarks.expand(noise) == values)
        #expect(Set(values.split(separator: " ")).count == 5)
        #expect(try SVGMarks.expand("<repeat count='1'>{floor(sqrt(9)+abs(cos(pi)))}</repeat>") == "4")
    }

    @Test func invalidOrOversizeRepeatFailsBeforeImport() throws {
        for source in [
            "<repeat count='1'>", "<repeat count='0'>a</repeat>", "<repeat count='4097'>a</repeat>",
            "<repeat count='4000'>a</repeat><repeat count='97'>b</repeat>",
            "<repeat count='2'><repeat count='2'>a</repeat></repeat>",
            "<repeat count='2\">a</repeat>",
            "<repeat count='1'>" + String(repeating: "{i}", count: 1025) + "</repeat>",
            "<repeat count='4096'>" + String(repeating: "x", count: 513) + "</repeat>",
            "<repeat count='4000'>" + String(repeating: "{i}", count: 500) + "</repeat>",
        ] {
            #expect(throws: ToolError.self) { try SVGMarks.expand(source) }
        }
        for formula in [
            "", "t/0", "i;1", "f(i)", "5 6", "(i", "sqrt(-1)", "1000001", String(repeating: "-", count: 129) + "1",
        ] {
            #expect(throws: ToolError.self) { try SVGMarks.expand("<repeat count='2'>{\(formula)}</repeat>") }
        }
    }

    @Test func guideExamplesAndCopyLimit() throws {
        let examples = SVGMarks.guide.split(separator: "\n").filter { $0.hasPrefix("<repeat") }
        #expect(examples.count == 2)
        for example in examples {
            let expanded = try SVGMarks.expand(String(example))
            #expect(!expanded.contains("{"))
            #expect(!expanded.contains("repeat"))
        }
        let dots = try SVGMarks.expand("<repeat count='4096'><circle cx='{i}'/></repeat>")
        #expect(dots.hasSuffix("<circle cx='4095'/>"))
    }

    @Test func repeatedStrokesReachTheImportedRaster() throws {
        let project = try TempProject("draw")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        let write = try #require(server.tools.first { $0.name == "asset_write" })
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="60" height="10"><repeat count="3"><rect x="{20*i}" width="10" height="10"/></repeat></svg>
            """
        _ = try write.run(["name": "ink.png", "svg": .string(svg), "width": 60])
        let data = try Data(contentsOf: project.store.assetsURL.appendingPathComponent("ink.png"))
        let pixels = try #require(NSBitmapImageRep(data: data))
        for x in [5, 25, 45] {
            #expect(pixels.colorAt(x: x, y: 5)?.alphaComponent == 1)
            #expect(pixels.colorAt(x: x + 10, y: 5)?.alphaComponent == 0)
        }
        #expect(Guide.topic("marks") == SVGMarks.guide)
    }
}
