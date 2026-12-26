import Foundation

extension ProjectStore {
    public struct HistoryEntry: Codable, Sendable, Identifiable {
        public var rev: Int
        public var time: String
        public var summary: String
        public var source: String?
        public var changed: [String]?
        public var id: Int { rev }
    }

    public func snapshot(_ id: String, rev: Int) -> Scene? {
        guard SafeName.isComponent(id) else { return nil }
        return JSONFile.read(Scene.self, from: historyFile(id, rev))
    }

    static let historyLimit = 200

    func historyDir(_ id: String) -> URL {
        url.appendingPathComponent(ProjectLayout.history).appendingPathComponent(id)
    }
    func historyFile(_ id: String, _ rev: Int) -> URL { historyDir(id).appendingPathComponent("\(rev).json") }

    func recordHistory<T: Encodable>(
        _ value: T, key: String, rev: Int, summary: String, source: String?, changed: [String]?
    ) throws {
        try FileManager.default.createDirectory(at: historyDir(key), withIntermediateDirectories: true)
        try writeSnapshot(JSONFormat.pretty().encode(value), to: historyFile(key, rev))
        appendHistory(key: key, rev: rev, summary: summary, source: source, changed: changed)
    }

    func appendHistory(key: String, rev: Int, summary: String, source: String?, changed: [String]?) {
        let dir = historyDir(key)
        let e = HistoryEntry(
            rev: rev, time: ISO8601DateFormatter().string(from: Date()), summary: summary,
            source: source, changed: changed?.isEmpty == true ? nil : changed)
        JSONL.append(e, to: dir.appendingPathComponent("log.jsonl"), encoder: JSONEncoder())
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap {
            Int($0.replacingOccurrences(of: ".json", with: ""))
        }.sorted()
        for r in files.dropLast(ProjectStore.historyLimit) {
            try? FileManager.default.removeItem(at: historyFile(key, r))
        }
    }

    public func history(_ id: String) -> [HistoryEntry] { history(key: id) }

    func history(key id: String) -> [HistoryEntry] {
        guard SafeName.isComponent(id),
            let data = try? String(contentsOf: historyDir(id).appendingPathComponent("log.jsonl"), encoding: .utf8)
        else { return [] }
        let all = data.split(separator: "\n").compactMap {
            try? JSONDecoder().decode(HistoryEntry.self, from: Data($0.utf8))
        }
        return all.filter { FileManager.default.fileExists(atPath: historyFile(id, $0.rev).path) }
    }

    @discardableResult
    public func revert(_ id: String, to rev: Int, source: ChangeSource = .cli) throws -> Scene {
        try SafeName.component(id, what: "scene id")
        guard let data = try? Data(contentsOf: historyFile(id, rev)) else {
            throw ModelError.notFound("rev \(rev) of '\(id)'")
        }
        let old = try JSONDecoder().decode(Scene.self, from: data)
        return try save(scene: old, summary: "revert to \(rev)", source: source)
    }
}
