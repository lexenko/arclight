import Foundation
import Testing
import simd

@testable import ArclightCore
@testable import ArclightMCP

struct SolidAssetTests {
    @Test func solidsBecomeReusableModelsWithPreciseDimensions() throws {
        let project = try TempProject(scenes: [Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let write = try #require(server.tools.first { $0.name == "asset_write" })
        let list = try #require(server.tools.first { $0.name == "asset_list" })
        for kind in ["cylinder", "roundedBox", "sphere"] {
            let request: [String: JSONValue] = [
                "name": .string(kind), "solid": .string(kind), "dimensions": [30, 50, 36],
            ]
            let report = try write.run(request)
            #expect(report.first?["text"]?.string?.contains(kind + ".obj") == true)
            let mesh = try Mesh.load(project.store.assetsURL.appendingPathComponent(kind + ".obj"))
            #expect(mesh.triangleCount > 50)
            #expect(mesh.vertices.allSatisfy { abs(simd_length($0.normal) - 1) < 0.002 })
            let b = mesh.bounds
            #expect(simd_distance(b.min, [-15, -25, -18]) < 0.003)
            #expect(simd_distance(b.max, [15, 25, 18]) < 0.003)
        }
        let second = try write.run(["name": "sphere.obj", "solid": "sphere"])
        #expect(second.first?["text"]?.string?.contains("sphere-2.obj") == true)
        let report = try list.run(["name": ".OBJ"])
        #expect(report.first?["text"]?.string?.contains("4 asset(s)") == true)
        let empty = try list.run(["name": ".glb"])
        #expect(empty.first?["text"]?.string?.contains("0 asset(s)") == true)
        #expect(throws: (any Error).self) { try list.run(["name": "../project.json"]) }
    }

    @Test func numericMeshIsReencodedAndCannotReferenceOtherFiles() throws {
        let project = try TempProject(scenes: [Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        let tool = try #require(server.tools.first { $0.name == "asset_write" })
        func write(_ source: String) throws {
            _ = try tool.run(["name": "facet.obj", "base64": .string(Data(source.utf8).base64EncodedString())])
        }
        let triangle = "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n"
        try write("# artist comment\n" + triangle)
        let file = project.store.assetsURL.appendingPathComponent("facet.obj")
        #expect(try Mesh.load(file).triangleCount == 1)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("artist comment"))
        for extra in ["mtllib ../shared.mtl", "f 1 2 8", "f 1 2 2", "v nan 0 0", "v 0 0 1e100", "o name"] {
            #expect(throws: (any Error).self) { try write(triangle + extra) }
        }
        for invalid: [String: JSONValue] in [
            ["solid": "roundedBox", "bevel": 4], ["solid": "roundedBox", "bevel": 1e-30],
            ["solid": "sphere", "bevel": 0.2], ["solid": "sphere", "dimensions": [1, -1, 1]],
            ["solid": "sphere", "dimensions": [1, .null, 1]], ["solid": "cylinder", "svg": "<svg/>"],
            ["solid": "sphere", "dimensions": [1, 1, 1, 1]], ["solid": "other"],
        ] {
            #expect(throws: (any Error).self) { try tool.run(invalid.merging(["name": "facet"]) { $1 }) }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: project.store.assetsURL.path)
        #expect(files.filter { $0.hasSuffix(".obj") } == ["facet.obj"])
    }

    @Test(.requiresMetal) func missingNumericSamplesGiveAnActionableErrorWithoutSaving() throws {
        let project = try TempProject(scenes: [Scene(id: "shot")])
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path)
        var s = try project.store.scene("shot")
        let keys = (0..<40).map { Keyframe(t: Double($0) / 30, v: .null) }
        s.nodes = [Node(id: "part", type: "shape", props: ["x": .keys(keys)])]
        do {
            try server.validate(s)
            Issue.record("Missing coordinates should not save")
        } catch {
            let reason = String(describing: error)
            #expect(reason.contains("array bounds") && reason.contains("more validation issues"))
            #expect(reason.count < 2500)
        }
    }
}
