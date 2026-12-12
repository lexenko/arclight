import Foundation

public enum ProjectLayout {
    public static let hiddenFolder = ".arclight"
    public static let projectFile = "project.json"
    public static let scenes = "scenes"
    public static let thumbnails = "thumbnails"
    public static let assets = "assets"
    public static let exports = "exports"
    public static let templates = "templates"
    public static let symbols = "symbols"
    public static let history = ".history"

    public static func hidden(_ path: String, in project: URL) -> URL {
        project.appendingPathComponent(hiddenFolder).appendingPathComponent(path)
    }
}
