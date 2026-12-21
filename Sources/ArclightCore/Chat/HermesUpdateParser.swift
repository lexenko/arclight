import Foundation

struct HermesUpdateParser {
    var model: String?
    private(set) var contextWindow: Int?
    private var choices: [String: [String: JSONValue]] = [:]
    private var plans: Set<String> = []
    private var openTools: Set<String> = []
    private var modelPhaseStart: Date?
    private(set) var activeModelTime: Double = 0

    init(model: String? = nil) { self.model = model }

    mutating func beginTurn(now: Date = Date()) {
        modelPhaseStart = now
        activeModelTime = 0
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

    mutating func finalizeModelTime(now: Date = Date()) -> Double {
        pauseModelTime(now: now)
        return activeModelTime
    }

    mutating func feed(_ update: JSONValue, now: Date = Date()) -> [ChatEvent] {
        guard let kind = update["sessionUpdate"]?.string else { return [] }
        switch kind {
        case "agent_message_chunk":
            guard let text = update["content"]?["text"]?.string, !text.isEmpty else { return [] }
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.text(text)]
        case "agent_thought_chunk":
            guard let text = update["content"]?["text"]?.string, !text.isEmpty else { return [] }
            if openTools.isEmpty { resumeModelTime(now: now) }
            return [.thinking(text)]
        case "tool_call":
            return feedToolCall(update, now: now)
        case "tool_call_update":
            return feedToolUpdate(update, now: now)
        case "plan":
            return feedPlan(update)
        case "usage_update":
            return feedUsage(update)
        default:
            return []
        }
    }

    private mutating func feedToolCall(_ update: JSONValue, now: Date) -> [ChatEvent] {
        guard let id = update["toolCallId"]?.string else { return [] }
        let name = Self.toolName(from: update["title"]?.string ?? "tool")
        let rawInput =
            update["rawInput"]?.object
            ?? Self.firstText(update["content"]?.array).flatMap {
                try? JSONDecoder().decode(JSONValue.self, from: Data($0.utf8))
            }?.object
        if name == ChatPlan.toolName {
            plans.insert(id)
            if let rawInput, let p = try? ChatPlan.parse(rawInput) { return [.plan(p)] }
            return []
        }
        if name == ChatChoice.toolName {
            choices[id] = rawInput ?? [:]
            return []
        }
        let wasEmpty = openTools.isEmpty
        openTools.insert(id)
        if wasEmpty { pauseModelTime(now: now) }
        let inputStr: String
        if let rawInput {
            inputStr = ChatPrompt.compact(.object(rawInput))
        } else if let text = Self.firstText(update["content"]?.array) {
            inputStr = text
        } else {
            inputStr = "{}"
        }
        return [.toolStart(id: id, name: name, input: inputStr)]
    }

    private mutating func feedToolUpdate(_ update: JSONValue, now: Date) -> [ChatEvent] {
        guard let id = update["toolCallId"]?.string else { return [] }
        let status = update["status"]?.string
        guard status == "completed" || status == "failed" else { return [] }
        let output = update["rawOutput"]
        let ok = status == "completed" && output?["isError"]?.bool != true && output?["is_error"]?.bool != true
        if plans.remove(id) != nil { return [] }
        let content = Self.extractContent(update)
        if let input = choices.removeValue(forKey: id) {
            if ok, let c = try? ChatChoice.parse(id: id, input: input) { return [.choice(c)] }
            return [
                .toolStart(id: id, name: ChatChoice.toolName, input: ChatPrompt.compact(.object(input))),
                .toolEnd(id: id, ok: false, summary: ChatPrompt.summary(content), image: nil),
            ]
        }
        guard openTools.remove(id) != nil else { return [] }
        if openTools.isEmpty { resumeModelTime(now: now) }
        return [
            .toolEnd(
                id: id, ok: ok, summary: ChatPrompt.summary(content), image: ChatPrompt.firstImage(content))
        ]
    }

    private func feedPlan(_ update: JSONValue) -> [ChatEvent] {
        let entries = update["entries"]?.array ?? []
        var steps: [ChatPlan.Step] = []
        for (i, e) in entries.enumerated() {
            guard let rawTitle = e["content"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                !rawTitle.isEmpty
            else { continue }
            let cancelled = rawTitle.hasPrefix("[cancelled] ")
            let cleanTitle = cancelled ? String(rawTitle.dropFirst("[cancelled] ".count)) : rawTitle
            let title = steps.contains { $0.title == cleanTitle } ? "\(cleanTitle) (\(i + 1))" : cleanTitle
            let st: ChatPlan.Status
            if cancelled {
                st = .skipped
            } else {
                switch e["status"]?.string {
                case "completed": st = .done
                case "in_progress": st = .active
                default: st = .pending
                }
            }
            steps.append(ChatPlan.Step(title: title, status: st))
        }
        guard !steps.isEmpty else { return [] }
        return [.plan(ChatPlan(goal: "Plan", steps: Array(steps.prefix(15))))]
    }

    private mutating func feedUsage(_ update: JSONValue) -> [ChatEvent] {
        if let size = update["size"]?.double.map(Int.init), size > 0 {
            contextWindow = size
        }
        if let used = update["used"]?.double.map(Int.init), used > 0 {
            return [
                .usage(
                    ChatUsage(
                        scope: .occupancy, model: model, tokens: ChatTokens(input: used),
                        contextWindow: contextWindow))
            ]
        }
        return []
    }

    static func toolName(from title: String) -> String {
        let base = title.range(of: ": ").map { String(title[..<$0.lowerBound]) } ?? title
        return ChatToolPrefix.strip(base)
    }

    private static func firstText(_ blocks: [JSONValue]?) -> String? {
        guard let blocks else { return nil }
        for b in blocks {
            if let t = b["content"]?["text"]?.string, !t.isEmpty { return t }
            if let t = b["text"]?.string, !t.isEmpty { return t }
        }
        return nil
    }

    private static func extractContent(_ update: JSONValue) -> [JSONValue] {
        var out: [JSONValue] = []
        let content = update["content"]?.array ?? []
        let items = content.isEmpty ? update["rawOutput"]?["content"]?.array ?? [] : content
        for item in items {
            let block = item["content"] ?? item
            switch block["type"]?.string {
            case "text":
                if let t = block["text"]?.string { out.append(["type": "text", "text": .string(t)]) }
            case "image":
                if let data = block["data"]?.string {
                    out.append([
                        "type": "image", "data": .string(data),
                        "mimeType": .string(block["mimeType"]?.string ?? "image/png"),
                    ])
                }
            default:
                break
            }
        }
        if out.isEmpty, let raw = update["rawOutput"]?.string, !raw.isEmpty {
            out.append(["type": "text", "text": .string(raw)])
        }
        return out
    }
}
