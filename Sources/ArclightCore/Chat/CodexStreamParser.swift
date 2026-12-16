import Foundation

struct CodexStreamParser {
    private(set) var sessionId: String?
    private(set) var error: String?
    var model: String?
    var contextWindow: Int?
    private(set) var lastSessionTokens: ChatTokens
    private(set) var started = false
    private var lastMessageID: String?
    private var textSeen: [String: String] = [:]
    private var thinkingSeen: [String: String] = [:]
    private var openTools: Set<String> = []
    private var finishedTools: Set<String> = []
    private var choices: [String: [String: JSONValue]] = [:]
    private var plans: Set<String> = []
    private var idScope: String
    private var seenTurn = false
    private var modelPhaseStart: Date?
    private var activeModelTime: Double = 0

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
            modelPhaseStart = now
            activeModelTime = 0
            return []
        case "item.started", "item.updated", "item.completed":
            return feedItem(v, completed: type == "item.completed", now: now)
        case "turn.completed":
            error = nil
            pauseModelTime(now: now)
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

    private mutating func pauseModelTime(now: Date) {
        if let start = modelPhaseStart {
            activeModelTime += max(0, now.timeIntervalSince(start))
            modelPhaseStart = nil
        }
    }

    private mutating func resumeModelTime(now: Date) {
        if modelPhaseStart == nil { modelPhaseStart = now }
    }

    private mutating func turnUsage(_ u: JSONValue?) -> [ChatEvent] {
        var total = ChatTokens()
        if let u, u.object != nil {
            let rawInput = u["input_tokens"]?.double.map(Int.init) ?? 0
            let cached = u["cached_input_tokens"]?.double.map(Int.init) ?? 0
            let cacheWrite = u["cache_write_input_tokens"]?.double.map(Int.init) ?? 0
            let uncached = max(0, rawInput - cached - cacheWrite)
            let output = u["output_tokens"]?.double.map(Int.init) ?? 0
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
        let trackedTime: Double? = activeModelTime >= 0.05 ? activeModelTime : nil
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
        case "mcp_tool_call":
            return feedMCPTool(item, id: id, completed: completed, now: now)
        case "custom_tool_call", "function_call", "tool_call", "dynamic_tool_call", "code_mode":
            let name = item["tool"]?.string ?? item["name"]?.string ?? itemType
            let status = item["status"]?.string
            return emitSimpleTool(
                id: id, name: ChatToolPrefix.strip(name), input: "",
                finished: completed || status == "failed" || status == "completed",
                ok: status != "failed" && item["error"]?.string == nil && item["error"]?.object == nil,
                summary: item["error"]?["message"]?.string ?? item["error"]?.string ?? "", now: now)
        case "command_execution":
            return feedCommand(item, id: id, completed: completed, now: now)
        case "web_search":
            return feedWebSearch(item, id: id, completed: completed, now: now)
        case "file_change":
            return feedFileChange(item, id: id, completed: completed, now: now)
        case "todo_list":
            return feedTodoList(item)
        case "error":
            if let msg = item["message"]?.string, !msg.isEmpty {
                if msg.hasPrefix("clamping ") && msg.contains("hook timeout") { return [] }
                return [.notice(msg)]
            }
            return []
        case "image_generation", "image_generation_call":
            return feedNativeImageGen(item, id: id, completed: completed, now: now)
        case _
        where itemType.lowercased() == "extension" && item["kind"]?.string?.lowercased().contains("image_gen") == true:
            return feedNativeImageGen(item, id: id, completed: completed, now: now)
        default:
            return []
        }
    }

    private mutating func feedNativeImageGen(
        _ item: JSONValue, id: String, completed: Bool, now: Date
    ) -> [ChatEvent] {
        let prompt =
            item["revisedPrompt"]?.string ?? item["revised_prompt"]?.string
            ?? item["prompt"]?.string ?? ""
        let saved = item["savedPath"]?.string ?? item["saved_path"]?.string
        let failure = item["failure"]?.string
        let status = item["status"]?.string
        let finished = completed || status == "completed" || status == "failed"
        let ok = status != "failed" && failure == nil
        let summary =
            failure
            ?? (saved.map { "Codex image_gen → \(URL(fileURLWithPath: $0).lastPathComponent)" } ?? "Codex image_gen")
        let input = ChatPrompt.compact(["prompt": .string(String(prompt.prefix(160)))])
        return emitSimpleTool(
            id: id, name: "image_generate", input: input, finished: finished, ok: ok, summary: summary, now: now)
    }

    private mutating func feedText(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let text =
            item["text"]?.string
            ?? (item["content"]?.array ?? []).compactMap { $0["text"]?.string }.joined()
        let prev = textSeen[id] ?? ""
        let delta: String
        if text.hasPrefix(prev) {
            delta = String(text.dropFirst(prev.count))
        } else if prev.isEmpty {
            delta = text
        } else {
            delta = ""
        }
        if completed { textSeen.removeValue(forKey: id) } else { textSeen[id] = text }
        guard !delta.isEmpty else { return [] }
        if openTools.isEmpty { resumeModelTime(now: now) }
        let separate = lastMessageID != nil && lastMessageID != id
        lastMessageID = id
        return [.text((separate ? "\n\n" : "") + delta)]
    }

    private mutating func feedReasoning(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let summary = item["summary"]?.array?.compactMap { $0["text"]?.string }.joined(separator: "\n")
        let text = item["text"]?.string ?? item["summary"]?.string ?? summary ?? ""
        let seen = thinkingSeen[id]
        let delta: String
        if let seen {
            delta = text.hasPrefix(seen) ? String(text.dropFirst(seen.count)) : ""
        } else {
            delta = text
        }
        if completed { thinkingSeen.removeValue(forKey: id) } else { thinkingSeen[id] = text }
        if !delta.isEmpty {
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.thinking(delta)]
        }
        if seen == nil {
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.thinking("")]
        }
        return []
    }

    private mutating func feedMCPTool(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        guard !finishedTools.contains(id) else { return [] }
        let tool = item["tool"]?.string ?? "tool"
        let server = item["server"]?.string ?? ""
        let qualified = server.isEmpty || tool.hasPrefix("mcp") ? tool : "mcp__" + server + "__" + tool
        let name = ChatToolPrefix.strip(qualified)
        let argsValue = decodeArguments(item["arguments"])
        let argsObj = argsValue.object ?? [:]
        let status = item["status"]?.string
        let finished = completed || status == "completed" || status == "failed"
        if name == ChatPlan.toolName {
            return handlePlanTool(id: id, argsObj: argsObj, finished: finished)
        }
        if name == ChatChoice.toolName {
            return handleChoiceTool(item: item, id: id, argsObj: argsObj, status: status, finished: finished)
        }
        var out: [ChatEvent] = []
        if !openTools.contains(id) {
            if openTools.isEmpty { pauseModelTime(now: now) }
            openTools.insert(id)
            out.append(.toolStart(id: id, name: name, input: ChatPrompt.compact(argsValue)))
        }
        if finished {
            finishedTools.insert(id)
            openTools.remove(id)
            if openTools.isEmpty { resumeModelTime(now: now) }
            let content = Self.extractMCPContent(item["result"])
            let err = item["error"]?["message"]?.string ?? item["error"]?.string
            let isResultErr = item["result"]?["isError"]?.bool ?? item["result"]?["is_error"]?.bool ?? false
            let ok = status != "failed" && err == nil && !isResultErr
            out.append(
                .toolEnd(
                    id: id, ok: ok, summary: err ?? ChatPrompt.summary(content), image: ChatPrompt.firstImage(content)))
        }
        return out
    }

    private mutating func handlePlanTool(id: String, argsObj: [String: JSONValue], finished: Bool) -> [ChatEvent] {
        var out: [ChatEvent] = []
        if !plans.contains(id), let p = try? ChatPlan.parse(argsObj) {
            plans.insert(id)
            out.append(.plan(p))
        }
        if finished { plans.remove(id) }
        return out
    }

    private mutating func handleChoiceTool(
        item: JSONValue, id: String, argsObj: [String: JSONValue], status: String?, finished: Bool
    ) -> [ChatEvent] {
        if !argsObj.isEmpty || choices[id] == nil { choices[id] = argsObj }
        guard finished else { return [] }
        finishedTools.insert(id)
        let input = choices.removeValue(forKey: id) ?? argsObj
        let content = Self.extractMCPContent(item["result"])
        let err = item["error"]?["message"]?.string ?? item["error"]?.string
        let isResultErr = item["result"]?["isError"]?.bool ?? item["result"]?["is_error"]?.bool ?? false
        let ok = status != "failed" && err == nil && !isResultErr
        if ok, let c = try? ChatChoice.parse(id: id, input: input) { return [.choice(c)] }
        return [
            .toolStart(id: id, name: ChatChoice.toolName, input: ChatPrompt.compact(.object(input))),
            .toolEnd(id: id, ok: false, summary: err ?? ChatPrompt.summary(content), image: nil),
        ]
    }

    private mutating func feedCommand(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let status = item["status"]?.string
        let finished = completed || status == "completed" || status == "failed" || status == "declined"
        let input = ChatPrompt.compact(["command": .string(item["command"]?.string ?? "")])
        let exitCode = item["exit_code"]?.double.map(Int.init)
        let ok = status != "failed" && status != "declined" && (exitCode == nil || exitCode == 0)
        let rawOut = (item["aggregated_output"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = rawOut.count > 400 ? String(rawOut.prefix(400)) + "…" : rawOut
        return emitSimpleTool(
            id: id, name: "terminal", input: input, finished: finished, ok: ok, summary: summary, now: now)
    }

    private mutating func feedWebSearch(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let q = item["query"]?.string ?? ""
        return emitSimpleTool(
            id: id, name: "web_search", input: ChatPrompt.compact(["query": .string(q)]),
            finished: completed, ok: true, summary: q, now: now)
    }

    private mutating func feedFileChange(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let changes = item["changes"]?.array ?? []
        let paths = changes.compactMap { $0["path"]?.string }
        let input = ChatPrompt.compact(["paths": .array(paths.map { .string($0) })])
        let ok = item["status"]?.string != "failed"
        let summary = changes.compactMap { c in
            c["path"]?.string.map { (c["kind"]?.string.map { "\($0): " } ?? "") + $0 }
        }.joined(separator: ", ")
        return emitSimpleTool(
            id: id, name: "patch", input: input, finished: completed, ok: ok, summary: summary, now: now)
    }

    private mutating func emitSimpleTool(
        id: String, name: String, input: String, finished: Bool, ok: Bool, summary: String, now: Date
    ) -> [ChatEvent] {
        guard !finishedTools.contains(id) else { return [] }
        var out: [ChatEvent] = []
        if !openTools.contains(id) {
            if openTools.isEmpty { pauseModelTime(now: now) }
            openTools.insert(id)
            out.append(.toolStart(id: id, name: name, input: input))
        }
        if finished {
            finishedTools.insert(id)
            openTools.remove(id)
            if openTools.isEmpty { resumeModelTime(now: now) }
            out.append(.toolEnd(id: id, ok: ok, summary: summary, image: nil))
        }
        return out
    }

    private func feedTodoList(_ item: JSONValue) -> [ChatEvent] {
        let raw = item["items"]?.array ?? []
        var steps: [ChatPlan.Step] = []
        var seenActive = false
        for (i, entry) in raw.enumerated() {
            guard let text = entry["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else { continue }
            let title = steps.contains { $0.title == text } ? "\(text) (\(i + 1))" : text
            let done = entry["completed"]?.bool ?? false
            let st: ChatPlan.Status
            if done {
                st = .done
            } else if !seenActive {
                st = .active
                seenActive = true
            } else {
                st = .pending
            }
            steps.append(ChatPlan.Step(title: title, status: st))
        }
        guard !steps.isEmpty else { return [] }
        return [.plan(ChatPlan(goal: "Plan", steps: Array(steps.prefix(15))))]
    }

    private func decodeArguments(_ raw: JSONValue?) -> JSONValue {
        guard let raw, raw != .null else { return [:] }
        if let str = raw.string,
            let decoded = try? JSONDecoder().decode(JSONValue.self, from: Data(str.utf8))
        {
            return decoded
        }
        return raw
    }

    static func extractMCPContent(_ result: JSONValue?) -> [JSONValue] {
        guard let result, result != .null else { return [] }
        if let blocks = result["content"]?.array {
            var out: [JSONValue] = []
            for b in blocks {
                switch b["type"]?.string {
                case "text":
                    if let t = b["text"]?.string { out.append(["type": "text", "text": .string(t)]) }
                case "image":
                    if let data = b["data"]?.string ?? b["source"]?["data"]?.string {
                        let mime =
                            b["mimeType"]?.string ?? b["mime_type"]?.string
                            ?? b["source"]?["media_type"]?.string ?? "image/png"
                        out.append(["type": "image", "data": .string(data), "mimeType": .string(mime)])
                    }
                default:
                    if let t = b["text"]?.string { out.append(["type": "text", "text": .string(t)]) }
                }
            }
            if !out.isEmpty { return out }
        }
        if let sc = result["structured_content"], sc != .null {
            return [["type": "text", "text": .string(ChatPrompt.compact(sc))]]
        }
        if let s = result.string, !s.isEmpty {
            return [["type": "text", "text": .string(s)]]
        }
        return []
    }
}
