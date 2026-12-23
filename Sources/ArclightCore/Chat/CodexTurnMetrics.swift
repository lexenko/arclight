import Foundation

/// Codex exec reports aggregate processing, not context occupancy. Only inspect
/// metadata for the matching completed turn in this project's own local session.
public struct CodexTurnMetrics: Sendable {
    public var context: Int?
    public var window: Int?
    public var requests = 0
    public var reasoning = 0
    public var customCalls = 0
    public var compacted = false

    public static func read(session: String, project: URL, turn: ChatTurn) -> Self? {
        read(session: session, project: project, turn: turn, environment: ProcessInfo.processInfo.environment)
    }

    static func read(session: String, project: URL, turn: ChatTurn, environment: [String: String]) -> Self? {
        guard UUID(uuidString: session) != nil, let finished = turn.finished,
            let milliseconds = Int64(session.replacingOccurrences(of: "-", with: "").prefix(12), radix: 16)
        else { return nil }
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd"
        let home = CodexModelCatalog.resolveHome(codexHome: nil, environment: environment)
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
            URL(fileURLWithPath: cwd).standardizedFileURL.path == project.standardizedFileURL.path
        else { return nil }
        do {
            try file.seek(toOffset: 0)
            return try scan(file, turn: turn, finished: finished)
        } catch { return nil }
    }

    /// Streams the whole rollout in bounded chunks: the matching turn can sit far
    /// ahead of the tail once later turns or large tool outputs pass the old 2MB window.
    private static func scan(_ file: FileHandle, turn: ChatTurn, finished: Date) throws -> Self? {
        var result = Self()
        var matching = false
        func consume(_ line: Data) -> Self? {
            // A compacted record can include an entire replacement history. Inspect
            // only its envelope, never retain or decode the summary itself.
            let prefix = String(decoding: line.prefix(200), as: UTF8.self)
            if matching, prefix.contains(#""type":"compacted""#),
                prefix.components(separatedBy: #""payload""#).first?.contains(#""type":"compacted""#) == true
            {
                result.compacted = true
            }
            guard line.count < 65536 else { return nil }
            guard
                ["context_compacted", "task_started", "task_complete", "token_count", "custom_tool_call\""].contains(
                    where: prefix.contains),
                let event = try? JSONDecoder().decode(JSONValue.self, from: line), let p = event["payload"]
            else { return nil }
            switch p["type"]?.string {
            case "task_started":
                result = Self()
                let start = p["started_at"]?.double ?? 0
                matching =
                    start >= turn.started.timeIntervalSince1970 - 2 && start <= finished.timeIntervalSince1970 + 1
            case "context_compacted" where matching:
                result.compacted = true
            case "custom_tool_call" where matching:
                result.customCalls += 1
            case "token_count" where matching:
                guard let info = p["info"], let usage = info["last_token_usage"],
                    let used = usage["total_tokens"]?.double, let total = info["model_context_window"]?.double,
                    used > 0, used < 1e9, total > 0, total < 1e9
                else { return nil }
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
            return nil
        }

        var line = Data()
        var overflow = false
        while let chunk = try file.read(upToCount: 262144), !chunk.isEmpty {
            var start = chunk.startIndex
            while let nl = chunk[start...].firstIndex(of: 0x0A) {
                if !overflow {
                    line.append(contentsOf: chunk[start..<nl])
                    if let found = consume(line) { return found }
                }
                line.removeAll(keepingCapacity: true)
                overflow = false
                start = chunk.index(after: nl)
            }
            if !overflow {
                line.append(contentsOf: chunk[start...])
                if line.count >= 65536 {
                    _ = consume(line)
                    overflow = true
                    line.removeAll(keepingCapacity: true)
                }
            }
        }
        if !overflow, !line.isEmpty { return consume(line) }
        return nil
    }
}
