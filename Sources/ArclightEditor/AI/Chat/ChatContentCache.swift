import AppKit
import ArclightCore

/// Keep NSCache's eviction behavior without flattening structured keys or
/// converting values to NSObject at every call site.
final class ChatContentCache<Key: Hashable, Value> {
    private final class CacheKey: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? CacheKey)?.key == key }
    }

    private final class Entry {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    private let entries = NSCache<CacheKey, Entry>()
    init(limit: Int) { entries.countLimit = limit }

    func value(for key: Key, remember: Bool = true, make: () -> Value) -> Value {
        let lookup = CacheKey(key)
        if let hit = entries.object(forKey: lookup) { return hit.value }
        let value = make()
        if remember { entries.setObject(Entry(value), forKey: lookup) }
        return value
    }
}

enum ChatImageCache {
    // A tool can replace its preview without changing the transcript item ID.
    private static let cache = ChatContentCache<Data, NSImage?>(limit: 60)

    static func image(_ item: ChatItem) -> NSImage? {
        guard let data = item.image else { return nil }
        return cache.value(for: data) { NSImage(data: data) }
    }
}
