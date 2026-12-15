import Foundation

/// Codex exec reports aggregate processing, not context occupancy. Only inspect
/// metadata for the matching completed turn in this project's own local session.
public struct CodexTurnMetrics: Sendable {
    public var context: Int?
    public var window: Int?
    public var requests = 0
    public var reasoning = 0
    public var customCalls = 0

    public static func read(session: String, project: URL, turn: ChatTurn) -> Self? {
        guard UUID(uuidString: session) != nil, let finished = turn.finished,
            let milliseconds = Int64(session.replacingOccurrences(of: "-", with: "").prefix(12), radix: 16)
        else { return nil }
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let home = CodexModelCatalog.resolveHome(codexHome: nil, environment: ProcessInfo.processInfo.environment)
        let root = home.appendingPathComponent("sessions")
        let dir = root.appendingPathComponent(formatter.string(from: date))
        guard
            let path = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .first(where: { $0.lastPathComponent.hasSuffix("-" + session + ".jsonl") }),
            PathGuard.isInside(path, root: root), let file = try? FileHandle(forReadingFrom: path)
        else { return nil }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 262144)?.split(separator: 10).first,
            let meta = try? JSONDecoder().decode(JSONValue.self, from: Data(header))["payload"],
            meta["id"]?.string == session, let cwd = meta["cwd"]?.string,
            URL(fileURLWithPath: cwd).standardizedFileURL.path == project.standardizedFileURL.path,
            let length = try? file.seekToEnd()
        else { return nil }
        do {
            try file.seek(toOffset: length > 2097152 ? length - 2097152 : 0)
            guard let data = try file.read(upToCount: 2097152) else { return nil }
            var result = Self()
            var matching = false
            for line in data.split(separator: 10) where line.count < 65536 {
                let prefix = String(decoding: line.prefix(200), as: UTF8.self)
                guard
                    ["task_started", "task_complete", "token_count", "custom_tool_call\""].contains(
                        where: prefix.contains),
                    let event = try? JSONDecoder().decode(JSONValue.self, from: Data(line)), let p = event["payload"]
                else { continue }
                switch p["type"]?.string {
                case "task_started":
                    result = Self()
                    let start = p["started_at"]?.double ?? 0
                    matching =
                        start >= turn.started.timeIntervalSince1970 - 2 && start <= finished.timeIntervalSince1970 + 1
                case "custom_tool_call" where matching:
                    result.customCalls += 1
                case "token_count" where matching:
                    guard let info = p["info"], let usage = info["last_token_usage"],
                        let used = usage["total_tokens"]?.double, let total = info["model_context_window"]?.double,
                        used > 0, used < 1e9, total > 0, total < 1e9
                    else { continue }
                    result.context = Int(used)
                    result.window = Int(total)
                    result.requests += 1
                    result.reasoning += Int(min(1e9, max(0, usage["reasoning_output_tokens"]?.double ?? 0)))
                case "task_complete" where matching:
                    if let end = p["completed_at"]?.double, abs(end - finished.timeIntervalSince1970) < 5 {
                        return result
                    }
                    matching = false
                default: break
                }
            }
        } catch { return nil }
        return nil
    }
}
