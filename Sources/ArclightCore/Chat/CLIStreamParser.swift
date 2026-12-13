import Foundation

struct CLIStreamParser {
    private(set) var sessionId: String?
    private(set) var error: String?
    private(set) var model: String?
    private var meter = UsageMeter()
    private(set) var started = false
    private var toolNames: [String: String] = [:]
    private var choices: [String: [String: JSONValue]] = [:]
    private var plans: Set<String> = []

    mutating func feed(_ line: Data, now: Date = Date()) -> [ChatEvent] {
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: line), let type = v["type"]?.string else {
            return []
        }
        if let s = v["session_id"]?.string { sessionId = s }
        if type != "system" { started = true }
        switch type {
        case "system":
            if v["subtype"]?.string == "init", let m = v["model"]?.string { model = m }
            return v["subtype"]?.string == "thinking_tokens" ? [.thinking("")] : []
        case "rate_limit_event":
            return v["rate_limit_info"].flatMap { ChatLimits(cli: $0, now: now) }.map { [.limits($0)] } ?? []
        case "stream_event":
            return feedStreamEvent(v)
        case "assistant":
            return feedAssistant(v)
        case "user":
            return feedUser(v)
        case "result":
            if v["is_error"]?.bool == true {
                error = v["result"]?.string ?? (v["subtype"]?.string).map { "the agent stopped: \($0)" }
            }
            return takeUsage() + (Self.turnUsage(v, model: model).map { [.usage($0)] } ?? [])
        default:
            return []
        }
    }

    private mutating func feedStreamEvent(_ v: JSONValue) -> [ChatEvent] {
        guard let ev = v["event"] else { return [] }
        if v["parent_tool_use_id"]?.string == nil {
            switch ev["type"]?.string {
            case "message_start":
                let unfinished = takeUsage()
                meter.feed(ev)
                return unfinished
            case "message_delta":
                meter.feed(ev)
                return []
            case "message_stop":
                return takeUsage()
            default:
                break
            }
        }
        if ev["type"]?.string == "content_block_start", ev["content_block"]?["type"]?.string == "thinking" {
            return [.thinking("")]
        }
        guard ev["type"]?.string == "content_block_delta", let d = ev["delta"] else {
            return []
        }
        switch d["type"]?.string {
        case "text_delta": return (d["text"]?.string).map { [.text($0)] } ?? []
        case "thinking_delta":
            return (d["thinking"]?.string).flatMap { $0.isEmpty ? nil : [.thinking($0)] } ?? []
        default: return []
        }
    }

    private mutating func feedAssistant(_ v: JSONValue) -> [ChatEvent] {
        (v["message"]?["content"]?.array ?? []).compactMap { b in
            guard b["type"]?.string == "tool_use", let id = b["id"]?.string else { return nil }
            let name = ChatToolPrefix.strip(b["name"]?.string ?? "")
            toolNames[id] = name
            if name == ChatPlan.toolName {
                plans.insert(id)
                if let p = try? ChatPlan.parse(b["input"]?.object ?? [:]) { return .plan(p) }
                return nil
            }
            if name == ChatChoice.toolName {
                choices[id] = b["input"]?.object ?? [:]
                return nil
            }
            return .toolStart(id: id, name: name, input: ChatPrompt.compact(b["input"] ?? [:]))
        }
    }

    private mutating func feedUser(_ v: JSONValue) -> [ChatEvent] {
        (v["message"]?["content"]?.array ?? []).flatMap { b -> [ChatEvent] in
            guard b["type"]?.string == "tool_result", let id = b["tool_use_id"]?.string else { return [] }
            if plans.remove(id) != nil { return [] }
            if let input = choices.removeValue(forKey: id) {
                let ok = !(b["is_error"]?.bool ?? false)
                if ok, let c = try? ChatChoice.parse(id: id, input: input) { return [.choice(c)] }
                let why = b["content"]?.string ?? ChatPrompt.summary(b["content"]?.array ?? [])
                return [
                    .toolStart(id: id, name: ChatChoice.toolName, input: ChatPrompt.compact(.object(input))),
                    .toolEnd(id: id, ok: false, summary: why, image: nil),
                ]
            }
            let content: [JSONValue]
            if let s = b["content"]?.string {
                content = [["type": "text", "text": .string(s)]]
            } else {
                content = (b["content"]?.array ?? []).map { c in
                    guard c["type"]?.string == "image", let src = c["source"] else { return c }
                    return ["type": "image", "data": src["data"] ?? "", "mimeType": src["media_type"] ?? ""]
                }
            }
            let ok = !(b["is_error"]?.bool ?? false)
            return [
                .toolEnd(
                    id: id, ok: ok, summary: ChatPrompt.summary(content), image: ChatPrompt.firstImage(content))
            ]
        }
    }

    private mutating func takeUsage() -> [ChatEvent] {
        meter.take(fallbackModel: model).map { [.usage($0)] } ?? []
    }

    static func turnUsage(_ v: JSONValue, model: String?) -> ChatUsage? {
        func int(_ x: JSONValue?) -> Int? { x?.double.map { Int($0) } }
        let since = v["model_usage_since_last_result"]?.object
        let all = v["modelUsage"]?.object
        var u = ChatUsage(scope: .turn, model: model)
        if let since {
            for (_, m) in since.sorted(by: { $0.key < $1.key }) {
                u.tokens += ChatTokens(cliModelUsage: m)
                u.webSearches += int(m["webSearchRequests"]) ?? 0
                if let c = m["costUSD"]?.double { u.cost = (u.cost ?? 0) + c }
            }
        } else if let usage = v["usage"], usage.object != nil {
            u.tokens.merge(api: usage)
            u.webSearches = int(usage["server_tool_use"]?["web_search_requests"]) ?? 0
        }
        u.sessionCost = v["total_cost_usd"]?.double
        u.requests = int(v["num_turns"])
        u.modelTime = v["duration_api_ms"]?.double.map { $0 / 1000 }
        if let main = mainModel(since ?? [:], model: model) ?? mainModel(all ?? [:], model: model) {
            if u.model == nil { u.model = main.id }
            u.contextWindow = int(main.usage["contextWindow"])
        }
        guard !u.tokens.isEmpty || u.cost != nil || u.sessionCost != nil || u.requests != nil else { return nil }
        return u
    }

    static func mainModel(_ entries: [String: JSONValue], model: String?) -> (id: String, usage: JSONValue)? {
        let hit =
            model.flatMap { m in entries[m].map { (m, $0) } ?? entries.first { $0.key.hasPrefix(m) } }
            ?? entries.max { ($0.value["outputTokens"]?.double ?? 0) < ($1.value["outputTokens"]?.double ?? 0) }
        return hit.map { (id: $0.0, usage: $0.1) }
    }
}
