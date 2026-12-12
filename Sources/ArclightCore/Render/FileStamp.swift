import Foundation
import QuartzCore

public enum FileStamp {
    public static var hold = false {
        didSet { if !hold { reset() } }
    }

    private static let lock = NSLock()
    private static var seen: [String: (stamp: Double, at: CFTimeInterval)] = [:]

    public static func of(_ path: String) -> Double {
        func modified() -> Double {
            var st = stat()
            guard stat(path, &st) == 0 else { return 0 }
            return Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9
        }
        guard hold else { return modified() }
        let now = CACurrentMediaTime()
        lock.lock()
        if let s = seen[path], now - s.at < 0.5 { lock.unlock(); return s.stamp }
        lock.unlock()
        let stamp = modified()
        lock.lock()
        if seen.count > 4096 { seen.removeAll(keepingCapacity: true) }
        seen[path] = (stamp, now)
        lock.unlock()
        return stamp
    }

    public static func reset() { lock.lock(); seen.removeAll(keepingCapacity: true); lock.unlock() }
}
