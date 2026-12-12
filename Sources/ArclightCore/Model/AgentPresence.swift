import Foundation

#if canImport(Darwin)
    import Darwin
#endif

public struct AgentPresence: Codable, Equatable, Identifiable, Sendable {
    public var pid: Int32
    public var client: String?
    public var clientVersion: String?
    public var started: String
    public var lastCall: String?
    public var tool: String?
    public var toolWrites: Bool?
    public var lastTool: String?
    public var lastSummary: String?
    public var lastWrite: Bool?
    public var lastOk: Bool?
    public var project: String?
    public var projects: [String]

    public var id: Int32 { pid }

    public init(
        pid: Int32, client: String? = nil, clientVersion: String? = nil, started: Date = Date(), project: String? = nil
    ) {
        self.pid = pid; self.client = client; self.clientVersion = clientVersion
        self.started = Timestamp.string(started)
        self.project = project
        self.projects = project.map { [$0] } ?? []
    }

    public enum Activity: String, Sendable { case idle, reading, editing }

    public static let busyWindow: TimeInterval = 4

    public func activity(now: Date = Date()) -> Activity {
        if tool != nil { return toolWrites == true ? .editing : .reading }
        if let d = lastCallDate, now.timeIntervalSince(d) < Self.busyWindow {
            return lastWrite == true ? .editing : .reading
        }
        return .idle
    }

    public var startedDate: Date? { Timestamp.parse(started) }
    public var lastCallDate: Date? { lastCall.flatMap(Timestamp.parse) }

    public var displayName: String { Self.displayName(client) }

    public func uses(_ project: URL) -> Bool {
        let p = Presence.key(project)
        return self.project == p || projects.contains(p)
    }

    public mutating func begin(_ tool: String, writes: Bool) {
        self.tool = tool; toolWrites = writes
    }

    public mutating func end(summary: String, wrote: Bool, ok: Bool, project: String?, at date: Date = Date()) {
        lastTool = tool; tool = nil; toolWrites = nil
        lastSummary = summary; lastWrite = wrote; lastOk = ok
        lastCall = Timestamp.string(date)
        if let project {
            self.project = project
            if !projects.contains(project) { projects.append(project) }
        }
    }

    public static func displayName(_ client: String?) -> String {
        guard let raw = client?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return "AI agent" }
        let c = raw.lowercased()
        let known: [(String, String)] = [
            ("claude-code", "Claude Code"), ("claude code", "Claude Code"), ("claude", "Claude"),
            ("hermes", "Hermes"),
            ("cursor", "Cursor"), ("codex", "Codex"), ("windsurf", "Windsurf"), ("gemini", "Gemini CLI"),
            ("visual studio code", "VS Code"), ("vscode", "VS Code"), ("copilot", "GitHub Copilot"),
            ("zed", "Zed"), ("cline", "Cline"), ("goose", "Goose"), ("continue", "Continue"), ("opencode", "opencode"),
        ]
        if let k = known.first(where: { c.contains($0.0) }) { return k.1 }
        return raw.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == " " })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

public struct EditorPresence: Codable, Equatable, Sendable {
    public var pid: Int32
    public var projects: [String]
    public var updated: String

    public init(pid: Int32, projects: [String], updated: Date = Date()) {
        self.pid = pid; self.projects = projects; self.updated = Timestamp.string(updated)
    }
}

public enum Presence {
    static var root: URL {
        let env = ProcessInfo.processInfo.environment
        if let o = env["ARCLIGHT_PRESENCE_DIR"], !o.isEmpty {
            return URL(fileURLWithPath: o)
        }
        return AppPaths.support
    }
    public static func key(_ project: URL) -> String { project.standardizedFileURL.resolvingSymlinksInPath().path }

    public static var agentsDir: URL { root.appendingPathComponent("agents") }
    public static var editorsDir: URL { root.appendingPathComponent("editors") }

    public static func write(_ a: AgentPresence, dir: URL = agentsDir) {
        save(a, to: dir.appendingPathComponent("\(a.pid).json"))
    }
    public static func remove(pid: Int32, dir: URL = agentsDir) {
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(pid).json"))
    }

    public static func agents(
        dir: URL = agentsDir, alive: (Int32) -> Bool = isArclightProcess, prune: Bool = true
    ) -> [AgentPresence] {
        load(AgentPresence.self, dir: dir, pid: \.pid, alive: alive, prune: prune)
            .sorted { ($0.started, $0.pid) < ($1.started, $1.pid) }
    }

    public static func write(_ e: EditorPresence, dir: URL = editorsDir) {
        let f = dir.appendingPathComponent("\(e.pid).json")
        if e.projects.isEmpty { try? FileManager.default.removeItem(at: f) } else { save(e, to: f) }
    }

    public static func editors(
        dir: URL = editorsDir, alive: (Int32) -> Bool = isAlive, prune: Bool = true
    ) -> [EditorPresence] {
        load(EditorPresence.self, dir: dir, pid: \.pid, alive: alive, prune: prune)
    }

    public static func editorHasOpen(_ project: URL, dir: URL = editorsDir, alive: (Int32) -> Bool = isAlive) -> Bool {
        let p = Presence.key(project)
        return editors(dir: dir, alive: alive).contains { $0.projects.contains(p) }
    }

    public static func isAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    public static func isArclightProcess(_ pid: Int32) -> Bool {
        guard isAlive(pid) else { return false }
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return true }
        let name = URL(fileURLWithPath: String(cString: buf)).lastPathComponent.lowercased()
        return name.hasPrefix("arclight")
    }

    private static func save<T: Encodable>(_ v: T, to f: URL) {
        try? JSONFile.write(v, to: f, encoder: JSONFormat.compact())
    }

    private static func load<T: Decodable>(
        _ type: T.Type, dir: URL, pid: KeyPath<T, Int32>, alive: (Int32) -> Bool, prune: Bool
    ) -> [T] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        let dec = JSONDecoder()
        var out: [T] = []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f), let v = try? dec.decode(T.self, from: data) else { continue }
            if alive(v[keyPath: pid]) { out.append(v) } else if prune { try? fm.removeItem(at: f) }
        }
        return out
    }
}
