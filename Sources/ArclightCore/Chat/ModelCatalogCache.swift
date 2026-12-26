import Foundation

/// Catalogs carry provider-specific capabilities and pricing. Keep a small
/// history of successful lookups and never publish an obsolete refresh.
final class ModelCatalogCache<Source: Hashable & Sendable, Catalog: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(source: Source, catalog: Catalog)] = []
    private var pending: [Source: UUID] = [:]

    func latest(where matches: (Source) -> Bool = { _ in true }) -> Catalog? {
        let snapshot = lock.withLock { entries }
        return snapshot.last { matches($0.source) }?.catalog
    }

    func fetch(
        from source: Source, force: Bool, usable: (Catalog) -> Bool,
        load: () async -> Catalog
    ) async -> Catalog {
        let id = UUID()
        let hit: Catalog? = lock.withLock {
            if !force, let hit = entries.last(where: { $0.source == source }) { return hit.catalog }
            pending[source] = id
            return nil
        }
        if let hit { return hit }

        let result = await load()
        let save = usable(result) && !Task.isCancelled
        return lock.withLock {
            guard pending[source] == id else {
                return entries.last(where: { $0.source == source })?.catalog ?? result
            }
            pending[source] = nil
            if save {
                entries.removeAll { $0.source == source }
                entries.append((source, result))
                if entries.count > 16 { entries.removeFirst() }
            }
            return result
        }
    }
}
