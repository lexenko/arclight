import ArclightCore
import Foundation

enum LibraryModel {

    static func createProject(
        in dir: URL, name: String, size: (Int, Int), fps: Double, template: Template?, styleID: String? = nil
    ) throws -> URL {
        let clean =
            name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled" : name.trimmingCharacters(in: .whitespaces)
        try SafeName.component(clean, what: "project name")
        let url = dir.appendingPathComponent(
            clean.hasSuffix(".arclight") ? clean : clean + ".arclight")
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            throw ModelError.invalid("\(url.lastPathComponent) already exists in \(dir.path)")
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let stage = dir.appendingPathComponent(".new-\(UUID().uuidString).arclight")
        defer { try? fm.removeItem(at: stage) }
        let store = try ProjectStore.create(at: stage, name: (clean as NSString).deletingPathExtension)
        var p = store.project
        p.size = [size.0, size.1]
        p.fps = fps
        if let t = template { for (k, v) in missingTokens(t, in: p) { p.theme[k] = v } }
        try store.update(project: p)
        var scene: Scene
        if let t = template {
            scene = try Templates.instantiate(
                t, params: [:], sceneId: slug(t.id).isEmpty ? "scene-1" : slug(t.id), canvas: size)
            scene.rev = 0
        } else {
            scene = Scene(id: "scene-1", duration: 5)
            scene.name = "Scene 1"; scene.background = .value("$bg")
        }
        try store.save(scene: scene, summary: template.map { "template \($0.id)" } ?? "create", source: .editor)
        if let styleID { try StyleLibrary.applyToProject(styleID, store: store) }
        try fm.moveItem(at: stage, to: url)
        return url
    }

    static func value(_ text: String, kind: String?) -> JSONValue? {
        switch kind {
        case "number": return Double(text.trimmingCharacters(in: .whitespaces)).map { .number($0) }
        case "json": return try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
        default: return .string(text)
        }
    }

    static func text(_ v: JSONValue?, kind: String?) -> String {
        guard let v else { return "" }
        let json = { (try? String(data: JSONFormat.compact().encode(v), encoding: .utf8)) ?? "" }
        if kind == "json" { return json() }
        if let s = v.string { return s }
        if let d = v.double { return d.rounded() == d && abs(d) < 1e15 ? String(Int64(d)) : String(d) }
        return json()
    }
}
