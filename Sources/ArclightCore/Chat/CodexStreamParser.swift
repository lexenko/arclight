import Foundation

struct CodexStreamParser {
    private(set) var sessionId: String?
    private(set) var error: String?
    var model: String?
    var contextWindow: Int?
    private(set) var lastSessionTokens: ChatTokens
    private(set) var started = false
    private var lastMessageID: String?
    private var textSeen = PartialText()
    private var thinkingSeen = PartialText()
    var tools = Tools()
    var timing = ChatModelTime()
    private var idScope: String
    private var seenTurn = false

    init(
        model: String? = nil, contextWindow: Int? = nil,
        priorSessionTokens: ChatTokens = ChatTokens(), idScope: String = UUID().uuidString
    ) {
        self.model = model
        self.contextWindow = contextWindow
        self.lastSessionTokens = priorSessionTokens
        self.idScope = idScope
    }

    mutating func feed(_ line: Data, now: Date = Date()) -> [ChatEvent] {
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: line),
            let type = v["type"]?.string
        else { return [] }
        started = true
        switch type {
        case "thread.started":
            if let tid = v["thread_id"]?.string, !tid.isEmpty { sessionId = tid }
            return []
        case "turn.started":
            lastMessageID = nil
            if seenTurn, !idScope.isEmpty { idScope = UUID().uuidString }
            seenTurn = true
            timing.begin(at: now)
            return []
        case "item.started", "item.updated", "item.completed":
            return feedItem(v, completed: type == "item.completed", now: now)
        case "turn.completed":
            error = nil
            timing.pause(at: now)
            return turnUsage(v["usage"])
        case "turn.failed":
            error = v["error"]?["message"]?.string ?? v["message"]?.string ?? "the Codex turn failed"
            return []
        case "error":
            let msg = v["message"]?.string ?? v["error"]?["message"]?.string ?? "Codex error"
            if msg.lowercased().hasPrefix("reconnecting") { return [.notice(msg)] }
            error = msg
            return []
        default:
            return []
        }
    }

    private mutating func turnUsage(_ u: JSONValue?) -> [ChatEvent] {
        var total = ChatTokens()
        if let u, u.object != nil {
            let rawInput = u["input_tokens"]?.chatCount ?? 0
            let cached = u["cached_input_tokens"]?.chatCount ?? 0
            let cacheWrite = u["cache_write_input_tokens"]?.chatCount ?? 0
            let uncached = max(0, rawInput - cached - cacheWrite)
            let output = u["output_tokens"]?.chatCount ?? 0
            total = ChatTokens(input: uncached, output: output, cacheRead: cached, cacheWrite: cacheWrite)
        }
        let tokens: ChatTokens
        if lastSessionTokens.isEmpty {
            tokens = total
        } else if total.prompt >= lastSessionTokens.prompt && total.output >= lastSessionTokens.output {
            tokens = ChatTokens(
                input: max(0, total.input - lastSessionTokens.input),
                output: max(0, total.output - lastSessionTokens.output),
                cacheRead: max(0, total.cacheRead - lastSessionTokens.cacheRead),
                cacheWrite: max(0, total.cacheWrite - lastSessionTokens.cacheWrite))
        } else if total.output >= lastSessionTokens.output {
            // Prompt counters can reset (e.g. after compaction) while output keeps
            // accumulating; count the new prompt in full but only the fresh output.
            tokens = ChatTokens(
                input: total.input, output: total.output - lastSessionTokens.output,
                cacheRead: total.cacheRead, cacheWrite: total.cacheWrite)
        } else {
            tokens = total
        }
        if !total.isEmpty { lastSessionTokens = total }
        let trackedTime: Double? = timing.elapsed >= 0.05 ? timing.elapsed : nil
        let ctx = contextWindow ?? model.flatMap { CodexModelCatalog.contextWindow(for: $0) }
        guard !tokens.isEmpty || trackedTime != nil else { return [] }
        return [
            .usage(
                ChatUsage(
                    scope: .turn, model: model, tokens: tokens, modelTime: trackedTime, contextWindow: ctx))
        ]
    }

    private func scopedID(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return UUID().uuidString }
        return idScope.isEmpty ? raw : "\(idScope):\(raw)"
    }

    private mutating func feedItem(_ v: JSONValue, completed: Bool, now: Date) -> [ChatEvent] {
        guard let item = v["item"], let itemType = item["type"]?.string else { return [] }
        let id = scopedID(item["id"]?.string)
        switch itemType {
        case "agent_message":
            return feedText(item, id: id, completed: completed, now: now)
        case "reasoning":
            return feedReasoning(item, id: id, completed: completed, now: now)
        default:
            return feedToolItem(item, type: itemType, id: id, completed: completed, now: now)
        }
    }

    /// Both reasoning and text updates contain the entire message so far.
    private struct PartialText {
        private var prior: [String: String] = [:]

        mutating func update(_ text: String, id: String, completed: Bool) -> (first: Bool, delta: String) {
            let previous = prior[id]
            if completed { prior.removeValue(forKey: id) } else { prior[id] = text }
            guard let previous else { return (true, text) }
            return (false, text.hasPrefix(previous) ? String(text.dropFirst(previous.count)) : "")
        }
    }

    private mutating func feedText(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let text =
            item["text"]?.string
            ?? (item["content"]?.array ?? []).compactMap { $0["text"]?.string }.joined()
        let delta = textSeen.update(text, id: id, completed: completed).delta
        guard !delta.isEmpty else { return [] }
        timing.resume(at: now)
        let separate = lastMessageID != nil && lastMessageID != id
        lastMessageID = id
        return [.text((separate ? "\n\n" : "") + delta)]
    }

    private mutating func feedReasoning(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let summary = item["summary"]?.array?.compactMap { $0["text"]?.string }.joined(separator: "\n")
        let text = item["text"]?.string ?? item["summary"]?.string ?? summary ?? ""
        let (first, delta) = thinkingSeen.update(text, id: id, completed: completed)
        guard first || !delta.isEmpty else { return [] }
        timing.resume(at: now)
        return [.thinking(delta)]
    }
}
