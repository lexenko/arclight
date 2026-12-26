import Foundation
import os

/// An edited asset may have been replaced by another file with the same
/// modification time. Include the file identity and keep nanosecond precision.
package struct AudioFileRevision: Hashable, Sendable {
    let key: String

    package init?(_ url: URL) {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        let modified = info.st_mtimespec, changed = info.st_ctimespec
        key =
            "\(url.standardizedFileURL.path)|\(info.st_dev):\(info.st_ino):\(info.st_size)"
            + "|\(modified.tv_sec):\(modified.tv_nsec)|\(changed.tv_sec):\(changed.tv_nsec)"
    }

    /// Playback keys already include the clip metadata. Stat each distinct
    /// source once in stable order and keep missing entries in their slots.
    package static func sources(of clips: [AudioRef], assets: URL) -> [Self?] {
        Set(clips.map(\.src)).sorted().map { Self(AssetPath.url($0, assets: assets)) }
    }
}

/// Each analysis has its own bounded cache. Never hold the lock while decoding
/// audio, and never cache a failed read or a value for a file that changed.
final class AudioAnalysisCache<Value: Sendable>: Sendable {
    private struct Key: Hashable {
        let file: AudioFileRevision
        let buckets: Int
    }

    private let entries = OSAllocatedUnfairLock(initialState: [Key: Value]())

    func value(for url: URL, buckets: Int = 0, compute: () -> Value?) -> Value? {
        guard let revision = AudioFileRevision(url) else { return nil }
        let key = Key(file: revision, buckets: buckets)
        if let hit = entries.withLock({ $0[key] }) { return hit }
        guard let value = compute() else { return nil }
        if AudioFileRevision(url) == revision {
            entries.withLock {
                if $0.count >= 128 { $0.removeAll(keepingCapacity: true) }
                $0[key] = value
            }
        }
        return value
    }
}
