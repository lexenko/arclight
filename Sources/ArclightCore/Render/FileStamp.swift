import Foundation
import QuartzCore

public enum FileStamp {
    private struct Entry {
        let status: AssetRevision.Status?
        let at: CFTimeInterval
    }

    private static let lock = NSLock()
    private static var holding = false
    private static var seen: [String: Entry] = [:]

    public static var hold: Bool {
        get { lock.withLock { holding } }
        set {
            lock.withLock {
                holding = newValue
                if !newValue { seen.removeAll(keepingCapacity: true) }
            }
        }
    }

    /// Chronological checks such as export freshness use the modification time.
    public static func of(_ path: String) -> Double { status(path)?.modified ?? 0 }

    /// Render and browser cache keys must distinguish assets with the same timestamp.
    package static func version(_ path: String) -> String { status(path)?.token ?? "-" }

    private static func status(_ path: String) -> AssetRevision.Status? {
        guard hold else { return AssetRevision.Status(path) }
        let now = CACurrentMediaTime()
        if let entry = lock.withLock({ seen[path] }), now - entry.at < 0.5 { return entry.status }
        let status = AssetRevision.Status(path)
        lock.withLock {
            guard holding else { return }
            if seen.count > 4096 { seen.removeAll(keepingCapacity: true) }
            seen[path] = Entry(status: status, at: now)
        }
        return status
    }

    public static func reset() { lock.withLock { seen.removeAll(keepingCapacity: true) } }
}
