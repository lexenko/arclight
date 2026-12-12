import Foundation

public enum AppPaths {
    static let folderName = "Arclight"

    public static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
            folderName)
    }

    public static func library(_ kind: String) -> URL {
        support.appendingPathComponent("library").appendingPathComponent(kind)
    }

    public static var logs: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs").appendingPathComponent(
            folderName)
    }

    public static var thumbs: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folderName).appendingPathComponent("thumbs")
    }

    public static var defaultProjects: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies").appendingPathComponent(
            folderName)
    }
}
