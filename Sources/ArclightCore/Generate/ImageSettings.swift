import Foundation

public enum ImageSettings {
    @TaskLocal private static var taskURL: URL?

    public static func withOverrideURL<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try $taskURL.withValue(url, operation: body)
    }

    static var url: URL { taskURL ?? AppPaths.support.appendingPathComponent("image-settings.json") }

    struct Stored: Codable, Equatable {
        var models: FalProvider.Models?
        var enabled: Bool?
        var confirmPaidGeneration: Bool?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: (path: String, mtime: Date?, stored: Stored)?

    static func read() -> Stored {
        let u = url
        let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let m = lock.withLock({ memo }), m.path == u.path, m.mtime == mtime {
            return m.stored
        }
        let s = JSONFile.read(Stored.self, from: u) ?? Stored()
        lock.withLock { memo = (u.path, mtime, s) }
        return s
    }

    static func write(_ s: Stored) {
        let u = url
        try? JSONFile.write(s, to: u, encoder: JSONEncoder())
        let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        lock.withLock { memo = (u.path, mtime, s) }
    }

    public static var models: FalProvider.Models {
        get { read().models ?? FalProvider.Models() }
        set { var s = read(); s.models = newValue; write(s) }
    }

    public static var enabled: Bool {
        get { read().enabled ?? true }
        set { var s = read(); s.enabled = newValue; write(s) }
    }

    public static var confirmPaidGeneration: Bool {
        get { read().confirmPaidGeneration ?? true }
        set { var s = read(); s.confirmPaidGeneration = newValue; write(s) }
    }
}
