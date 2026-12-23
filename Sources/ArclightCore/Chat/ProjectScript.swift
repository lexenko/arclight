import ArclightPrompts
import Foundation

public enum ProjectScript {
    public static let extensions = ["md", "txt", "srt", "vtt"]
    private static let maximumBytes = 2_000_000

    private static func location(_ project: URL) -> URL {
        project.appendingPathComponent(".arclight/script.md")
    }

    public static func load(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes, let text = String(data: data, encoding: .utf8),
            !text.contains("\0")
        else { throw CocoaError(.fileReadCorruptFile) }
        return text
    }

    public static func read(_ project: URL) -> String? {
        let url = location(project)
        guard PathGuard.isInside(url, root: project) else { return nil }
        return try? load(url)
    }

    public static func save(_ text: String, project: URL) throws {
        let url = location(project)
        guard PathGuard.isInside(url, root: project) else { throw CocoaError(.fileWriteNoPermission) }
        guard text.utf8.count <= maximumBytes, !text.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    public static func heading(_ scene: Scene) -> String {
        let name = (scene.name ?? "").components(separatedBy: .newlines).joined(separator: " ")
        return "## " + (name.isEmpty || name == scene.id ? "" : name + " ") + "[\(scene.id)]"
    }

    public static func excerpt(_ text: String, scene: String?) -> String? {
        guard !text.isEmpty else { return nil }
        let start =
            scene.flatMap { id in
                text.split(separator: "\n").first { $0.hasPrefix("#") && $0.hasSuffix("[\(id)]") }?.startIndex
                    ?? text.range(of: id, options: .caseInsensitive)?.lowerBound
            } ?? text.startIndex
        let chunk = text[start...].prefix(1400)
        if text.count <= 1400 { return text }
        let headings = text.split(separator: "\n").lazy.filter { $0.hasPrefix("#") || $0.contains("-->") }
            .prefix(8).map { String($0.prefix(55)) }.joined(separator: " · ")
        return "Excerpt only. Read more via script_get(offset, limit). \(headings)\n\(chunk)"
    }

    public static func orientation(_ store: ProjectStore, scene: String?, includeScript: Bool = true) -> String {
        let scenes = store.orderedScenes
        let current = scenes.firstIndex { $0.id == scene } ?? max(0, scenes.count - 1)
        let start = max(0, current - 3)
        var lines = ["<scene_continuity>\(scenes.count) scenes in order (project_get for all)"]
        for (i, sc) in scenes.enumerated().dropFirst(start).prefix(7) {
            let (w, h) = store.project.size(for: sc)
            let assets = sc.nodes.compactMap { $0.props["src"]?.json.string }.prefix(3).joined(separator: ",")
            let beats = [sc.markers?.first?.name, sc.markers?.last?.name].compactMap { $0 }.joined(separator: " → ")
            lines.append(
                "\(i + 1). \(sc.id) rev=\(sc.rev) nodes=\(sc.nodes.count) audio=\(sc.audibleClips.count) \(sc.duration)s \(w)x\(h)@\(sc.fps ?? store.project.fps) \(assets.prefix(120)) \(beats.prefix(90))"
            )
        }
        let previews = store.previewDrafts
        if !previews.isEmpty {
            lines.append("Preview drafts: " + previews.prefix(8).map(\.id).joined(separator: ", "))
        }
        if let direction = store.project.audioDirection {
            lines.append(
                "Confirmed audio direction " + ChatPrompt.compact((try? JSONValue(encoding: direction)) ?? .null))
        }
        if let clips = store.project.soundtrack {
            lines.append(
                "Joined soundtrack: " + clips.prefix(12).map { ($0.role ?? "") + "=" + $0.src }.joined(separator: ", "))
        }
        lines.append("</scene_continuity>")
        if includeScript, let script = read(store.url), let body = excerpt(script, scene: scene) {
            lines.append(Prompt.text("Runtime/Orchestration/script", ["body": body]))
        }
        return lines.joined(separator: "\n")
    }
}
