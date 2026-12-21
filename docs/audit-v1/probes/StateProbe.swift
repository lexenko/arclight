// Standalone observations for the 0.1.10 beta. See ../architecture.md for build instructions.
// Each example creates a private temporary project, exercises real methods, then removes it.
// No user project, network access, credentials, UI automation or actual image generation required.
import Foundation

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

EditorDocument.recordRecents = false
print("Arclight", ArclightVersion.display)

struct ProbeFailure: Error { let reason: String }

func example(_ label: String, _ scenes: [Scene], _ body: (ProjectStore) throws -> Void) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
    defer { try? FileManager.default.removeItem(at: folder) }
    do {
        let store = try ProjectStore.create(at: folder, name: label)
        for scene in scenes { try store.save(scene: scene) }
        print("\n" + label)
        try body(store)
    } catch { print("Probe threw", error) }
}

func invoke(_ name: String, on store: ProjectStore, _ args: [String: JSONValue]) throws {
    let server = MCPServer(projectPath: store.url.path)
    guard let tool = server.tools.first(where: { $0.name == name }) else {
        throw ProbeFailure(reason: "Missing tool " + name)
    }
    _ = try tool.run(args)
    try store.reload()
}

let base = Scene(id: "a", duration: 3)
func editFromAgent(_ store: ProjectStore) throws {
    try store.reload()
    try invoke(
        "scene_apply", on: store,
        [
            "scene": "a", "rev": .number(Double(try store.scene("a").rev)),
            "ops": [["op": "scene", "name": "Agent"]],
        ])
}

example("A1 Open a draft-only motion project", []) { store in
    try invoke("scene_create", on: store, ["id": "scene-1", "duration": 17, "draft": true])
    print("Before", store.draftScenes.count, "draft(s)", try store.scene("scene-1").duration, "seconds")
    _ = try EditorDocument(url: store.url)
    try store.reload()
    print(
        "After", store.draftScenes.count, "draft(s)", try store.scene("scene-1").duration, "seconds",
        "revisions", store.history("scene-1").map(\.rev))
}

example("A2 Redo after an agent edit", [base]) { store in
    let doc = try EditorDocument(url: store.url)
    doc.edit { $0.duration = 8 }
    print("Edit", doc.saveNow())
    doc.undoLatest()
    print("Undo", doc.saveNow())
    try editFromAgent(store)
    doc.poll()
    print("Name before Redo", doc.scene.name ?? "nil", "canRedo", doc.canRedo)
    doc.redoLatest()
    print("Redo", doc.saveNow())
    try store.reload()
    print("Name on disk", try store.scene("a").name ?? "nil", "duration", try store.scene("a").duration)
}

example("A3 Chat revert between an agent edit and the next poll", [base]) { store in
    let doc = try EditorDocument(url: store.url)
    let checkpoint = doc.chatCheckpoint()
    try editFromAgent(store)
    print("Reported restored", doc.revertChat(to: checkpoint))
    doc.poll()
    try store.reload()
    print("Name in editor", doc.scene.name ?? "nil", "on disk", try store.scene("a").name ?? "nil")
}

example("A4 A direct edit without a revision bump", [base]) { store in
    let doc = try EditorDocument(url: store.url)
    var external = try store.scene("a")
    external.name = "External"
    try JSONEncoder().encode(external).write(to: store.url.appendingPathComponent("scenes/a.json"), options: .atomic)
    doc.poll()
    print("Name in editor", doc.scene.name ?? "nil")
    doc.edit { $0.name = "Next" }
    print("Save", doc.saveNow())
    try store.reload()
    print("Names in history", store.history("a").map { store.snapshot("a", rev: $0.rev)?.name ?? "nil" })
}

example("A5 Theme undo across workspaces", [base]) { store in
    let original = store.project.theme["accent"]
    try store.save(
        thumbnail: Thumbnail(
            id: "p", artboards: [Artboard(id: "a")],
            theme: .detached(["accent": "#FF0000"])))
    let doc = try EditorDocument(url: store.url)
    doc.setWorkspace(.thumbnail)
    doc.setThemeToken("accent", "#00FF00")
    doc.setWorkspace(.motion)
    doc.undoLatest()
    try store.reload()
    print(
        "Original project accent", original?.string ?? "nil",
        "now", store.project.theme["accent"]?.string ?? "nil",
        "page", store.project.theme(for: try store.thumbnail("p"))["accent"]?.string ?? "nil")
}

example(
    "A6 Deferred image edit after switching scenes",
    ["a", "b"].map { id in
        Scene(
            id: id, duration: 3, nodes: [Node(id: "photo", type: "image", props: ["src": .value(.string(id + ".png"))])]
        )
    }
) { store in
    let doc = try EditorDocument(url: store.url)
    // Return a synthetic completion with the same operation shape as removeBackground.
    doc.runImageAI("Simulated edit") { _, _, _ in
        ImageAI.Result(
            asset: "a-cutout.png", ops: [["op": "set", "id": "photo", "src": "a-cutout.png"]],
            summary: "Simulated cutout", layer: "photo")
    }
    doc.open(scene: "b")
    let deadline = Date().addingTimeInterval(5)
    while doc.busy != nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    guard doc.busy == nil else { throw ProbeFailure(reason: "Timed out") }
    try store.reload()
    for id in ["a", "b"] {
        print("Source on disk", id, try store.scene(id).node("photo")?.props["src"]?.json.string ?? "nil")
    }
}

example("A7 Clean project with a project-only soundtrack", [base]) { store in
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".arclight")
    defer { try? FileManager.default.removeItem(at: destination) }
    var project = store.project
    var track = AudioRef(src: "music.wav")
    track.role = "music"
    project.soundtrack = [track]
    try store.update(project: project)
    try SceneMix.write(Stereo(count: 4800), to: store.assetsURL.appendingPathComponent(track.src))
    func mix(_ s: ProjectStore) throws -> Bool {
        try ProjectSound.checkedMix(
            scenes: s.orderedScenes, counts: [90], fps: 30,
            project: s.project, assets: s.assetsURL) != nil
    }
    print("Source mix built", try mix(store))
    let plan = try CleanProject(project: store.url)
    print("Manifest", plan.files)
    try plan.write(to: destination)
    let copy = try ProjectStore(url: destination)
    print("Doctor", Doctor.report(Doctor.check(copy)))
    do { print("Copy mix built", try mix(copy)) } catch { print("Copy mix failed", error) }
}

example("A8 Referenced scene missing on disk", [base, Scene(id: "b", duration: 2)]) { store in
    try FileManager.default.removeItem(at: store.url.appendingPathComponent("scenes/b.json"))
    try store.reload()
    print("Visible order", store.project.scenes, "Doctor", Doctor.report(Doctor.check(store)))
    var project = store.project
    project.name = "Rename"
    try store.update(project: project)
    let index = try Data(contentsOf: store.url.appendingPathComponent("project.json"))
    print("Index after rename", try JSONDecoder().decode(Project.self, from: index).scenes)
}

example("A9 Marker-only change", [base]) { store in
    let doc = try EditorDocument(url: store.url)
    doc.edit { $0.markers = [Marker(name: "Beat", t: 1)] }
    print("Save", doc.saveNow(), "summary", store.history("a").last?.summary ?? "missing")
}

example("A10 Synthetic future-format project", [base]) { store in
    let index = store.url.appendingPathComponent("project.json")
    func read() throws -> [String: Any] {
        guard let fields = try JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any] else {
            throw ProbeFailure(reason: "Expected project object")
        }
        return fields
    }
    var fields = try read()
    fields["formatVersion"] = 999
    fields["futureMetadata"] = ["owner": "fixture"]
    try JSONSerialization.data(withJSONObject: fields).write(to: index, options: .atomic)
    try store.reload()
    var project = store.project
    project.name = "Rename"
    try store.update(project: project)
    let revised = try read()
    print(
        "Version retained", revised["formatVersion"] != nil, "future field retained", revised["futureMetadata"] != nil)
}

example(
    "A11 MCP selection in a thumbnail workspace",
    [
        Scene(id: "a", duration: 3, nodes: [Node(id: "title", type: "text", props: ["text": .value("Motion title")])])
    ]
) { store in
    let node = Node(id: "title", type: "text", props: ["text": .value("Thumbnail title")])
    try store.save(thumbnail: Thumbnail(id: "p", artboards: [Artboard(id: "board", nodes: [node])]))
    let doc = try EditorDocument(url: store.url)
    doc.setWorkspace(.thumbnail)
    doc.selection = "title"
    let state = store.url.appendingPathComponent(".state.json")
    let deadline = Date().addingTimeInterval(3)
    while !FileManager.default.fileExists(atPath: state.path) && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    print("Document", doc.target, "selection", doc.scene.node("title")?.props["text"]?.json.string ?? "nil")
    let server = MCPServer(projectPath: store.url.path)
    guard let tool = server.tools.first(where: { $0.name == "editor_state" }) else {
        throw ProbeFailure(reason: "Missing editor_state")
    }
    print(try tool.run([:]).compactMap { $0.object?["text"]?.string }.joined())
}

example(
    "A12 Two MCP asset creations with one name",
    [
        Scene(id: "a", duration: 3, nodes: [Node(id: "icon", type: "image", props: ["src": .value("icon.png")])])
    ]
) { store in
    func writeIcon(_ color: String) throws {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="\(color)"/></svg>
            """
        try invoke("asset_write", on: store, ["name": "icon.png", "width": 16, "svg": .string(svg)])
    }
    let icon = store.assetsURL.appendingPathComponent("icon.png")
    try writeIcon("red")
    let before = try Data(contentsOf: icon)
    try writeIcon("blue")
    print("Original file changed", try Data(contentsOf: icon) != before, "revisions", store.history("a").map(\.rev))
}
