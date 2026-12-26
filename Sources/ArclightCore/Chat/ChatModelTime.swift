import Foundation

/// Model throughput excludes the union of all tool intervals, including overlaps.
struct ChatModelTime {
    private var tools = Set<String>()
    private var start: Date?
    private(set) var elapsed: TimeInterval = 0

    mutating func begin(at now: Date) {
        start = now
        elapsed = 0
    }

    mutating func resume(at now: Date) {
        if tools.isEmpty, start == nil { start = now }
    }

    mutating func pause(at now: Date) {
        guard let start else { return }
        elapsed += max(0, now.timeIntervalSince(start))
        self.start = nil
    }

    @discardableResult mutating func startTool(_ id: String, at now: Date) -> Bool {
        if tools.isEmpty { pause(at: now) }
        return tools.insert(id).inserted
    }

    @discardableResult mutating func endTool(_ id: String, at now: Date) -> Bool {
        guard tools.remove(id) != nil else { return false }
        resume(at: now)
        return true
    }
}
