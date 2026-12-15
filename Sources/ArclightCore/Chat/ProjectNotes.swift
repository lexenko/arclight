import Foundation

public enum ProjectNotes {
    public static let maxLength = 12000

    public static func url(_ project: URL) -> URL { project.appendingPathComponent(".arclight/context.md") }

    public static func read(_ project: URL) -> String? {
        guard let text = try? load(project), !text.isEmpty else { return nil }
        return String(text.prefix(maxLength))
    }

    public static func load(_ project: URL) throws -> String {
        let file = url(project)
        guard PathGuard.isInside(file, root: project) else { throw CocoaError(.fileReadNoPermission) }
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func write(_ text: String, project: URL) throws {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        let u = url(project)
        guard PathGuard.isInside(u, root: project) else { throw CocoaError(.fileWriteNoPermission) }
        if t.isEmpty {
            if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
            return
        }
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (t + "\n").write(to: u, atomically: true, encoding: .utf8)
    }
}
