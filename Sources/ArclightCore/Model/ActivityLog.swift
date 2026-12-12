import Foundation

public struct ActivityEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var time: String
    public var source: String
    public var agent: String?
    public var tool: String
    public var scene: String?
    public var summary: String
    public var changed: [String]?
    public var revBefore: Int?
    public var revAfter: Int?
    public var ok: Bool
    public var error: String?
    public var write: Bool
    public var detail: String?

    public init(
        source: ChangeSource, tool: String, scene: String? = nil, summary: String, changed: [String]? = nil,
        revBefore: Int? = nil, revAfter: Int? = nil, ok: Bool = true, error: String? = nil, write: Bool,
        detail: String? = nil, agent: String? = nil
    ) {
        self.id = String(UUID().uuidString.prefix(8)).lowercased()
        self.time = Timestamp.string()
        self.source = source.rawValue; self.tool = tool; self.scene = scene; self.summary = summary
        self.changed = changed; self.revBefore = revBefore; self.revAfter = revAfter
        self.ok = ok; self.error = error; self.write = write; self.detail = detail
        self.agent = agent
    }

    public var isAI: Bool { source == ChangeSource.ai.rawValue }

    public var who: String {
        switch ChangeSource(rawValue: source) {
        case .ai: return agent ?? "AI"
        case .cli: return "Command line"
        default: return "You"
        }
    }

    public var date: Date? { Timestamp.parse(time) }
}

public enum ActivityLog {
    public static func url(_ project: URL) -> URL { ProjectLayout.hidden("activity.jsonl", in: project) }

    public static func append(_ e: ActivityEntry, project: URL) {
        let f = url(project)
        if let size = JSONL.append(e, to: f), size > 2_000_000 { trim(f, keep: 2000) }
    }

    public static func read(project: URL, limit: Int = 500) -> [ActivityEntry] {
        guard let s = try? String(contentsOf: url(project), encoding: .utf8) else { return [] }
        let dec = JSONDecoder()
        return s.split(separator: "\n").suffix(limit).compactMap {
            try? dec.decode(ActivityEntry.self, from: Data($0.utf8))
        }
    }

    public static func size(project: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: url(project).path)[.size]) as? NSNumber)?.uint64Value ?? 0
    }

    public static func read(project: URL, after offset: UInt64) -> (entries: [ActivityEntry], offset: UInt64)? {
        guard let h = try? FileHandle(forReadingFrom: url(project)) else { return offset == 0 ? ([], 0) : nil }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd(), end >= offset, (try? h.seek(toOffset: offset)) != nil else { return nil }
        guard end > offset, let data = try? h.readToEnd(), let last = data.lastIndex(of: 0x0A) else {
            return ([], offset)
        }
        let dec = JSONDecoder()
        let whole = data[data.startIndex...last]
        let entries = whole.split(separator: 0x0A).compactMap { try? dec.decode(ActivityEntry.self, from: Data($0)) }
        return (entries, offset + UInt64(whole.count))
    }

    private static func trim(_ f: URL, keep: Int) {
        guard let s = try? String(contentsOf: f, encoding: .utf8) else { return }
        let lines = s.split(separator: "\n").suffix(keep)
        try? (lines.joined(separator: "\n") + "\n").write(to: f, atomically: true, encoding: .utf8)
    }
}

public enum SceneDiff {
    public struct Result: Equatable, Sendable {
        public var added: [String] = []
        public var removed: [String] = []
        public var modified: [String] = []
        public var sceneChanged = false
        public var all: [String] { added + removed + modified }
        public var isEmpty: Bool { all.isEmpty && !sceneChanged }

        public var summary: String {
            var parts: [String] = []
            func list(_ ids: [String]) -> String {
                ids.prefix(4).joined(separator: ", ") + (ids.count > 4 ? " +\(ids.count - 4)" : "")
            }
            if !added.isEmpty { parts.append("added " + list(added)) }
            if !removed.isEmpty { parts.append("removed " + list(removed)) }
            if !modified.isEmpty { parts.append("changed " + list(modified)) }
            if sceneChanged { parts.append("scene settings") }
            return parts.isEmpty ? "no changes" : parts.joined(separator: "; ")
        }
    }

    public static func diff(_ a: Scene?, _ b: Scene) -> Result {
        var r = Result()
        let old = Dictionary((a?.nodes ?? []).map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let new = Dictionary(b.nodes.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        for n in b.nodes {
            if let o = old[n.id] { if o != n { r.modified.append(n.id) } } else { r.added.append(n.id) }
        }
        for n in a?.nodes ?? [] where new[n.id] == nil { r.removed.append(n.id) }
        if let a {
            r.sceneChanged =
                a.duration != b.duration || a.background != b.background || a.camera != b.camera
                || a.fog != b.fog || a.post != b.post || a.size != b.size || a.fps != b.fps || a.name != b.name
            if r.all.isEmpty, a.nodes.map(\.id) != b.nodes.map(\.id) { r.modified = b.nodes.map(\.id) }
        }
        return r
    }
}
