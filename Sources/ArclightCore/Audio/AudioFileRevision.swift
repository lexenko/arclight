import Foundation

/// An edited asset may have been replaced by another file with the same
/// modification time. Include the file identity and keep nanosecond precision.
struct AudioFileRevision {
    let key: String

    init?(_ url: URL) {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let modified = info.st_mtimespec
        key =
            "\(url.standardizedFileURL.path)|\(info.st_dev):\(info.st_ino):\(info.st_size)"
            + "|\(modified.tv_sec):\(modified.tv_nsec)"
    }
}
