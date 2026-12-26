import Foundation

/// An asset may be overwritten in place or replaced with an older copy. Include
/// both identity and change time, retaining nanoseconds even when Date rounds them.
package struct AssetRevision: Hashable, Sendable {
    let key: String

    /// Recheck the actual file for decisions about pending work, even during playback.
    package init?(_ url: URL) {
        guard let status = Status(url.path) else { return nil }
        key = "\(url.standardizedFileURL.path)|\(status.token)"
    }

    struct Status: Sendable {
        let modified: Double
        let token: String

        init?(_ path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            let m = info.st_mtimespec, c = info.st_ctimespec
            modified = Double(m.tv_sec) + Double(m.tv_nsec) / 1e9
            token = "\(info.st_dev):\(info.st_ino):\(info.st_size)|\(m.tv_sec):\(m.tv_nsec)|\(c.tv_sec):\(c.tv_nsec)"
        }
    }
}
