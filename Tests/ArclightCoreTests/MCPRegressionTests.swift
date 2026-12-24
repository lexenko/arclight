import AVFoundation
import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

private struct Sandbox {
    let parent: URL
    let project: URL
    let store: ProjectStore

    init(scene: ArclightCore.Scene? = nil) throws {
        parent = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-ki-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        project = parent.appendingPathComponent("p.arclight")
        store = try ProjectStore.create(at: project, name: "p")
        if let scene { try store.save(scene: scene) }
    }

    func remove() { try? FileManager.default.removeItem(at: parent) }

    func outsideProject() -> [String] {
        let fm = FileManager.default
        let all = fm.enumerator(atPath: parent.path)?.allObjects as? [String] ?? []
        return all.filter { $0 != "p.arclight" && !$0.hasPrefix("p.arclight/") }.sorted()
    }
}

private func sampleScene(_ id: String = "a") -> ArclightCore.Scene {
    var s = ArclightCore.Scene(id: id, duration: 1)
    s.nodes = [Node(id: "t", type: "text", props: ["text": .value("hi"), "size": .value(40)])]
    return s
}

extension MCPServer {
    fileprivate func failure(_ name: String, _ args: [String: JSONValue]) -> String? {
        guard let tool = tools.first(where: { $0.name == name }) else { return "no such tool \(name)" }
        do { _ = try tool.run(args); return nil } catch { return "\(error)" }
    }
}

private final class BundleAnchor {}

private enum MCPChild {
    struct Outcome {
        var reason: Process.TerminationReason
        var status: Int32
        var stdout: String
        var stderr: String
    }

    static func binary() throws -> URL {
        let bundle = Bundle(for: BundleAnchor.self)
        try #require(bundle.bundlePath.hasSuffix(".xctest"), "test bundle not found: \(bundle.bundlePath)")
        let url = URL(fileURLWithPath: bundle.bundlePath).deletingLastPathComponent().appendingPathComponent("arclight")
        try #require(FileManager.default.isExecutableFile(atPath: url.path), "arclight binary missing next to tests")
        return url
    }

    static func call(project: URL?, tool: String, arguments: String) throws -> Outcome {
        let bin = try binary()
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("arclight-ki-child-\(UUID().uuidString)")
        let home = tmp.appendingPathComponent("home"), presence = tmp.appendingPathComponent("presence")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createDirectory(at: presence, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let inURL = tmp.appendingPathComponent("in.jsonl"), outURL = tmp.appendingPathComponent("out.txt")
        let errURL = tmp.appendingPathComponent("err.txt")
        let input = """
            {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"ki","version":"1"}}}
            {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"\(tool)","arguments":\(arguments)}}

            """
        try input.write(to: inURL, atomically: true, encoding: .utf8)
        fm.createFile(atPath: outURL.path, contents: nil)
        fm.createFile(atPath: errURL.path, contents: nil)
        let p = Process()
        p.executableURL = bin
        p.arguments = ["mcp"] + (project.map { ["--project", $0.path] } ?? [])
        var env = ProcessInfo.processInfo.environment
        env["CFFIXED_USER_HOME"] = home.path
        env["ARCLIGHT_PRESENCE_DIR"] = presence.path
        p.environment = env
        p.standardInput = try FileHandle(forReadingFrom: inURL)
        p.standardOutput = try FileHandle(forWritingTo: outURL)
        p.standardError = try FileHandle(forWritingTo: errURL)
        try p.run()
        p.waitUntilExit()
        return Outcome(
            reason: p.terminationReason, status: p.terminationStatus,
            stdout: (try? String(contentsOf: outURL, encoding: .utf8)) ?? "",
            stderr: (try? String(contentsOf: errURL, encoding: .utf8)) ?? "")
    }

    static func answeredCall(_ o: Outcome) -> Bool {
        o.stdout.split(separator: "\n").contains { line in
            guard let v = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)) else { return false }
            return v["id"]?.double == 2
        }
    }
}

@Suite(.serialized) struct MCPRegressionTests {

    @Test(.requiresMetal) func b7_templateInstantiateRejectsSceneIdsThatLeaveTheProject() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let server = MCPServer(projectPath: box.project.path)
        #expect(server.failure("scene_create", ["id": "../../esc-control"]) != nil)
        #expect(box.outsideProject().isEmpty)
        let err = server.failure(
            "template_instantiate", ["template": "stat-crowd", "scene": "../../esc-template"])
        let outside = box.outsideProject()
        #expect(err != nil, "call is rejected")
        #expect(outside.isEmpty, "nothing written outside the project: \(outside)")
    }

    @Test func b7_assetImportRejectsNamesThatLeaveTheProject() throws {
        let box = try Sandbox()
        let srcDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "arclight-ki-src-\(UUID().uuidString)")
        defer { box.remove(); try? FileManager.default.removeItem(at: srcDir) }
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let src = srcDir.appendingPathComponent("in.png")
        try Data([1, 2, 3]).write(to: src)
        let server = MCPServer(projectPath: box.project.path)
        let err = server.failure("asset_import", ["path": .string(src.path), "name": "../../esc-asset.png"])
        let outside = box.outsideProject()
        #expect(err != nil, "call is rejected")
        #expect(outside.isEmpty, "nothing written outside the project: \(outside)")
    }

    @Test func b7_templateSaveRejectsIdsThatLeaveTheLibrary() throws {
        let box = try Sandbox(scene: sampleScene("a"))
        defer { box.remove() }
        let server = MCPServer(projectPath: box.project.path)
        let err = server.failure(
            "template_save", ["scene": "a", "id": "../../esc-tpl", "name": "X", "scope": "project"])
        let outside = box.outsideProject()
        #expect(err != nil, "call is rejected")
        #expect(outside.isEmpty, "nothing written outside the project: \(outside)")
    }

    @Test func b4_importingAnAssetOntoItselfKeepsIt() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try FileManager.default.createDirectory(at: box.store.assetsURL, withIntermediateDirectories: true)
        let file = box.store.assetsURL.appendingPathComponent("a.png")
        try Data([9, 8, 7]).write(to: file)
        #expect(try box.store.importAsset(from: file) == "a.png")
        #expect((try? Data(contentsOf: file)) == Data([9, 8, 7]), "file still in assets/ with its content")
        let link = box.parent.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(try box.store.importAsset(from: link, name: "a.png") == "a.png")
        #expect((try? Data(contentsOf: file)) == Data([9, 8, 7]), "kept after importing through a symlink")
        let upper = box.store.assetsURL.appendingPathComponent("A.png")
        if FileManager.default.fileExists(atPath: upper.path) {
            _ = try box.store.importAsset(from: upper, name: "a.png")
            #expect((try? Data(contentsOf: file)) == Data([9, 8, 7]), "kept after a case-only rename")
        }
        let other = box.parent.appendingPathComponent("a.png")
        try Data([1]).write(to: other)
        _ = try box.store.importAsset(from: other, replace: true)
        #expect((try? Data(contentsOf: file)) == Data([1]))
    }

    struct TrapCase: CustomTestStringConvertible, Sendable {
        var name: String
        var tool: String
        var arguments: String
        var openProject = true
        var refused = true
        var testDescription: String { name }
    }

    static let trapCases: [TrapCase] = [
        .init(name: "history limit -1", tool: "history", arguments: #"{"scene":"a","limit":-1}"#),
        .init(name: "history limit 1e300", tool: "history", arguments: #"{"scene":"a","limit":1e300}"#),
        .init(name: "history revert_to 1e300", tool: "history", arguments: #"{"scene":"a","revert_to":1e300}"#),
        .init(
            name: "project_update size 1e300", tool: "project_update", arguments: #"{"size":[1e300,1e300]}"#),
        .init(
            name: "project_create size 1e300", tool: "project_create",
            arguments: #"{"path":"$P/new.arclight","size":[1e300,1e300]}"#, openProject: false),
        .init(
            name: "asset_write width 1e300", tool: "asset_write",
            arguments:
                #"{"name":"b.png","width":1e300,"svg":"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\"><rect width=\"8\" height=\"8\"/></svg>"}"#
        ),
        .init(
            name: "scene_apply rev 1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","rev":1e300,"ops":[{"op":"scene","name":"x"}]}"#),
        .init(
            name: "scene_apply add index 1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","ops":[{"op":"add","index":1e300,"node":{"id":"n","type":"group"}}]}"#,
            refused: false),
        .init(
            name: "scene_apply move index -1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","ops":[{"op":"move","id":"t","index":-1e300}]}"#, refused: false),
        .init(
            name: "scene_apply scene size 1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","ops":[{"op":"scene","size":[1e300,5]}]}"#),
        .init(name: "export scale 1e300", tool: "export", arguments: #"{"scale":1e300,"out_dir":"$P/x"}"#),
        .init(name: "export fps 1e300", tool: "export", arguments: #"{"fps":1e300,"out_dir":"$P/x"}"#),
        .init(
            name: "scene_apply scene fps 1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","ops":[{"op":"scene","fps":1e300}]}"#),
        .init(
            name: "scene_apply scene duration 1e300", tool: "scene_apply",
            arguments: #"{"scene":"a","ops":[{"op":"scene","duration":1e300}]}"#),
        .init(
            name: "scene_create duration 1e300", tool: "scene_create",
            arguments: #"{"id":"b","duration":1e300}"#),
        .init(
            name: "project_update fps 1e300", tool: "project_update", arguments: #"{"fps":1e300}"#),
    ]

    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["ARCLIGHT_TEST_TRAPS"] != nil,
            "B8 crashes child processes; set ARCLIGHT_TEST_TRAPS=1 to run"),
        arguments: trapCases)
    func b8_numbersDoNotTrapTheServer(_ c: TrapCase) throws {
        let box = try Sandbox(scene: sampleScene("a"))
        defer { box.remove() }
        let out = try MCPChild.call(
            project: c.openProject ? box.project : nil, tool: c.tool,
            arguments: c.arguments.replacingOccurrences(of: "$P", with: box.parent.path))
        #expect(out.reason == .exit, "terminated by signal \(out.status): \(out.stderr.prefix(200))")
        #expect(out.status == 0)
        #expect(MCPChild.answeredCall(out), "request answered")
        #expect(out.stdout.contains(#""isError":true"#) == c.refused, "refused: \(c.refused)")
    }

    @Test(arguments: [
        #"{"size":[4,4]}"#, #"{"size":[-100,5]}"#, #"{"fps":0}"#, #"{"fps":-30}"#,
    ]) func b11a_projectCreateChecksSizeAndFps(_ extra: String) throws {
        let box = try Sandbox()
        defer { box.remove() }
        let server = MCPServer(projectPath: nil)
        var args = try JSONDecoder().decode(JSONValue.self, from: Data(extra.utf8)).object ?? [:]
        args["path"] = .string(box.parent.appendingPathComponent("made.arclight").path)
        let err = server.failure("project_create", args)
        let opened = MCPServer(projectPath: box.project.path)
        let controlRejects = opened.failure("project_update", args.filter { $0.key != "path" }) != nil
        #expect(controlRejects, "project_update rejects \(extra)")
        #expect(err != nil, "call is rejected")
        #expect(!FileManager.default.fileExists(atPath: box.parent.appendingPathComponent("made.arclight").path))
    }

    @Test(.requiresMetal) func b11b_templateInstantiateChecksBeforeChangingTheTheme() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let before = box.store.project.theme
        let server = MCPServer(projectPath: box.project.path)
        let err = server.failure(
            "template_instantiate",
            ["template": "spotlight-cascade", "scene": "s", "params": ["nope": 1]])
        try #require(err != nil, "setup: the call must fail")
        let after = try ProjectStore(url: box.project).project.theme
        #expect(before["ink"] == nil, "setup: token absent before")
        #expect(after == before, "theme unchanged, got extra keys \(Set(after.keys).subtracting(before.keys))")
        #expect(server.failure("template_instantiate", ["template": "spotlight-cascade", "scene": "s"]) == nil)
        #expect(try ProjectStore(url: box.project).project.theme["ink"] != nil)
    }

    @Test func b11c_templateSaveDeclaresCategory() throws {
        let server = MCPServer(projectPath: nil)
        let tool = try #require(server.tools.first { $0.name == "template_save" })
        let props = try #require(tool.schema["properties"]?.object)
        #expect(props["scope"] != nil, "control: a declared argument is found")
        #expect(props["category"] != nil)
    }

    struct ReadCall: CustomTestStringConvertible, Sendable {
        var tool: String
        var arguments: String
        var testDescription: String { tool }
    }

    @Test(arguments: [
        ReadCall(tool: "project_get", arguments: "{}"),
        ReadCall(tool: "scene_get", arguments: #"{"scene":"a"}"#),
        ReadCall(tool: "note_list", arguments: "{}"),
    ]) func e8_readOnlyCallsAreLoggedAndTouchNothingElse(_ c: ReadCall) throws {
        let box = try Sandbox(scene: sampleScene("a"))
        defer { box.remove() }
        let log = ActivityLog.url(box.project)
        try #require(!FileManager.default.fileExists(atPath: log.path), "setup: no activity log yet")
        func files() -> [String: Data] {
            let all = FileManager.default.enumerator(atPath: box.project.path)?.allObjects as? [String] ?? []
            var out: [String: Data] = [:]
            for f in all where f != ".arclight/activity.jsonl" {
                if let d = try? Data(contentsOf: box.project.appendingPathComponent(f)) { out[f] = d }
            }
            return out
        }
        let server = MCPServer(projectPath: box.project.path)
        let before = files()
        try #require(server.tools.first { $0.name == c.tool }?.readOnly == true, "setup: \(c.tool) is read-only")
        let line =
            #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"\#(c.tool)","arguments":\#(c.arguments)}}"#
        server.handle(line)
        let entries = ActivityLog.read(project: box.project)
        #expect(entries.count == 1)
        #expect(entries.first?.tool == c.tool && entries.first?.write == false && entries.first?.ok == true)
        #expect(files() == before, "a read changes no other project file")
    }

    @Test func editorFrameRequiresAnExistingSceneAndContainedPNG() throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        let server = MCPServer(projectPath: box.project.path, chat: true)
        let capture = try #require(server.tools.first { $0.name == "editor_frame" })
        for args: [String: JSONValue] in [
            ["scene": "missing", "time": 0, "name": "cut.png"],
            ["scene": "a", "time": 1, "name": "cut.png"],
            ["scene": "a", "time": -1, "name": "cut.png"],
            ["scene": "a", "time": 0, "name": "../cut.png"],
            ["scene": "a", "time": 0, "name": "cut.mov"],
            ["scene": "a", "time": 0, "name": "cut.mp4"],
            ["scene": "a", "time": 0, "name": "cut.mp4", "end_time": 1, "duration": 1],
            ["scene": "a", "time": 0, "name": "cut.mp4", "end_time": 0.5, "duration": 20],
            ["scene": "a", "time": 0, "name": "cut.png", "end_time": 0.5, "duration": 1],
        ] {
            #expect(throws: (any Error).self) { try capture.run(args) }
        }
        #expect(box.outsideProject().isEmpty)
    }

    @Test func previewCanIsolateOneDraftWithoutPublishingIt() throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        var study = sampleScene("study")
        study.draft = true
        try box.store.save(scene: study)
        let before = try CleanProject(project: box.project)
        let preview = try CleanProject(project: box.project, previewScene: study.id)
        let target = box.parent.appendingPathComponent("frame.arclight")
        try preview.write(to: target)
        let opened = try ProjectStore(url: target)
        #expect(opened.orderedScenes.map(\.id) == ["study"])
        #expect(!before.files.contains("scenes/study.json"))
        #expect(try CleanProject(project: box.project) == before)
        #expect(try box.store.scene("study").isDraft)
        #expect(throws: (any Error).self) { try CleanProject(project: box.project, previewScene: "missing") }
    }

    @Test(.requiresMetal) func editorFrameRendersAnIsolatedCopy() throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        let before = try CleanProject(project: box.project)
        let result = try MCPChild.call(
            project: box.project, tool: "editor_frame",
            arguments: #"{"scene":"a","time":0.25,"name":"cut.png"}"#)
        #expect(result.status == 0)
        #expect(result.stdout.contains("src: cut.png"))
        #expect(try CleanProject(project: box.project) == before)
        #expect(box.outsideProject().isEmpty)
    }

    @Test(.requiresMetal) func editorScrubCanPlayBackwardsWithoutAnAudioTrack() async throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        let result = try MCPChild.call(
            project: box.project, tool: "editor_frame",
            arguments: #"{"scene":"a","time":0.9,"end_time":0.1,"duration":0.3,"name":"rewind.mp4"}"#)
        #expect(result.status == 0)
        #expect(result.stdout.contains("src: rewind.mp4"))
        let movie = AVURLAsset(url: box.store.assetsURL.appendingPathComponent("rewind.mp4"))
        let duration = try await movie.load(.duration).seconds
        let video = try await movie.loadTracks(withMediaType: .video)
        let audio = try await movie.loadTracks(withMediaType: .audio)
        #expect(abs(duration - 0.3) < 0.001)
        #expect(video.count == 1 && audio.isEmpty)
        #expect(box.outsideProject().isEmpty)
    }

    @Test(.requiresMetal) func defaultChatExportKeepsBothRevisions() throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        let chat = MCPServer(projectPath: box.project.path, chat: true)
        let export = try #require(chat.tools.first { $0.name == "export" })
        let args: [String: JSONValue] = ["frame": 0.1, "scale": 0.1]
        let first = try export.run(args)
        let second = try export.run(args)
        #expect(first != second)
        let folder = box.project.appendingPathComponent(ProjectLayout.exports)
        let entries = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(entries.filter { $0.hasSuffix(".png") }.count == 2)
        var explicit = args
        explicit["out_dir"] = .string(folder.path)
        #expect(throws: (any Error).self) { try export.run(explicit) }
    }

    @Test func chatModeDropsProjectSwitchingTools() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let chat = MCPServer(projectPath: box.project.path, chat: true)
        let names = Set(chat.tools.map(\.name))
        #expect(!names.contains("project_create") && !names.contains("project_open"))
        #expect(names.contains("ask_choice") && names.contains("update_plan"))
        let plain = MCPServer(projectPath: box.project.path)
        let plainNames = Set(plain.tools.map(\.name))
        #expect(plainNames.contains("project_create") && plainNames.contains("project_open"))
    }

    @Test(.requiresMetal) func chatModeConfinesFileOutputsToTheProject() throws {
        let box = try Sandbox(scene: sampleScene("a"))
        defer { box.remove() }
        let server = MCPServer(projectPath: box.project.path, chat: true)
        let outside = box.parent.appendingPathComponent("esc.png").path
        #expect(server.failure("render_frames", ["scene": "a", "save": .string(outside)]) != nil)
        #expect(
            server.failure(
                "export",
                ["scenes": ["a"], "format": "png", "frame": 0.1, "out_dir": .string(box.parent.path)]) != nil)
        #expect(
            server.failure(
                "render_frames", ["scene": "a", "save": .string(box.project.path + "/../esc-traversal.png")]) != nil)
        #expect(box.outsideProject().isEmpty)
        let inside = box.project.appendingPathComponent("sheet.png").path
        #expect(server.failure("render_frames", ["scene": "a", "save": .string(inside)]) == nil)
        #expect(FileManager.default.fileExists(atPath: inside))
    }
}

extension MCPRegressionTests {
    @Test func scriptAndProjectHistoryInChat() throws {
        let box = try Sandbox(scene: sampleScene())
        defer { box.remove() }
        let chat = MCPServer(projectPath: box.project.path, chat: true)
        #expect(chat.failure("history", [:]) == nil)
        #expect(chat.failure("history", ["revert_to": 1]) != nil)
        #expect(chat.failure("script_set", ["text": "Проект"]) == nil)
        #expect(ProjectScript.read(box.project) == "Проект")
        #expect(chat.failure("script_get", ["offset": 2, "limit": 2]) == nil)
        #expect(chat.failure("script_get", ["offset": -2]) != nil)
        let source = box.project.appendingPathComponent("script.srt")
        try "00:00:01 --> 00:00:02".write(to: source, atomically: true, encoding: .utf8)
        #expect(chat.failure("script_import", ["path": "script.srt"]) == nil)
        #expect(ProjectScript.read(box.project)?.contains("-->") == true)
        #expect(chat.failure("script_import", ["path": "../outside.txt"]) != nil)
    }
}
