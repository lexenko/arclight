import Foundation
import os

public enum ImageSettings {
    @TaskLocal private static var taskURL: URL?

    public static func withOverrideURL<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try $taskURL.withValue(url, operation: body)
    }

    static var url: URL { taskURL ?? AppPaths.support.appendingPathComponent("image-settings.json") }

    struct Stored: Codable, Equatable, Sendable {
        var models: FalProvider.Models?
        var enabled: Bool?
    }

    private static let memo = OSAllocatedUnfairLock<(path: String, mtime: Date?, stored: Stored)?>(initialState: nil)

    static func read() -> Stored {
        let u = url
        let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let m = memo.withLock({ $0 }), m.path == u.path, m.mtime == mtime {
            return m.stored
        }
        let s = JSONFile.read(Stored.self, from: u) ?? Stored()
        memo.withLock { $0 = (u.path, mtime, s) }
        return s
    }

    static func write(_ s: Stored) {
        let u = url
        do { try JSONFile.write(s, to: u, encoder: JSONEncoder()) } catch { return }
        let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        memo.withLock { $0 = (u.path, mtime, s) }
    }

    public static var models: FalProvider.Models {
        get { read().models ?? FalProvider.Models() }
        set { var s = read(); s.models = newValue; write(s) }
    }

    public static var enabled: Bool {
        get { read().enabled ?? true }
        set { var s = read(); s.enabled = newValue; write(s) }
    }

}
