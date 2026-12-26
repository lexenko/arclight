import Foundation

/// Providers may restart their item counters in a later session. Keep the first
/// ID in transcript order and give each subsequent occurrence a stable suffix.
struct ChatItemIDs {
    private var used: Set<String> = []
    private var nextSuffix: [String: Int] = [:]

    private mutating func claim(_ id: String) -> String {
        if used.insert(id).inserted { return id }
        var suffix = nextSuffix[id] ?? 2
        while !used.insert("\(id)#\(suffix)").inserted { suffix += 1 }
        nextSuffix[id] = suffix + 1
        return "\(id)#\(suffix)"
    }

    static func available(_ id: String, in items: [ChatItem]) -> String {
        guard items.contains(where: { $0.id == id }) else { return id }
        var ids = ChatItemIDs(used: Set(items.map(\.id)))
        return ids.claim(id)
    }

    static func repair(items: inout [ChatItem], turns: inout [ChatTurn]) {
        var ids = ChatItemIDs()
        if items.allSatisfy({ ids.used.insert($0.id).inserted }) { return }
        ids.used.removeAll(keepingCapacity: true)
        var targets: [String: TurnTargets] = [:]
        for i in items.indices {
            let original = items[i].id
            let resolved = ids.claim(original)
            if items[i].kind == .user || items[i].kind == .choice {
                targets[original, default: TurnTargets()].append(resolved, at: items[i].created ?? .distantPast)
            }
            if original == resolved { continue }
            items[i].id = resolved
            items[i].choice?.id = resolved
            items[i].approval?.id = resolved
        }
        for i in turns.indices {
            guard let original = turns[i].item, let matches = targets[original] else { continue }
            turns[i].item = matches.target(at: turns[i].started)
        }
    }

    /// A turn points to the last matching user message or choice in file order
    /// created by its start time. A later row with an earlier timestamp always
    /// wins over the rows it shadows, even for out-of-order legacy timestamps.
    private struct TurnTargets {
        var entries: [(time: Date, id: String)] = []

        mutating func append(_ id: String, at time: Date) {
            while let last = entries.last, last.time >= time { entries.removeLast() }
            entries.append((time, id))
        }

        func target(at start: Date) -> String? {
            var low = 0, high = entries.count
            while low < high {
                let mid = (low + high) / 2
                if entries[mid].time <= start { low = mid + 1 } else { high = mid }
            }
            // Older saves sometimes predate all of the recorded messages.
            return low == 0 ? entries.last?.id : entries[low - 1].id
        }
    }
}
