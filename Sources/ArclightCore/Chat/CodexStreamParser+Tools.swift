import Foundation

extension CodexStreamParser {
    struct Tools {
        var finished: Set<String> = []
        var choices: [String: [String: JSONValue]] = [:]
        var plans: Set<String> = []
    }

    mutating func feedToolItem(
        _ item: JSONValue, type itemType: String, id: String, completed: Bool, now: Date
    ) -> [ChatEvent] {
        switch itemType {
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

    private mutating func feedMCPTool(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        guard !tools.finished.contains(id) else { return [] }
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
        return emitTool(id: id, name: name, input: ChatPrompt.compact(argsValue), finished: finished, now: now) {
            let result = ToolResult(item: item, status: status)
            return .toolEnd(
                id: id, ok: result.ok, summary: result.summary, image: ChatPrompt.firstImage(result.content))
        }
    }

    private struct ToolResult {
        let content: [JSONValue]
        let error: String?
        let ok: Bool
        var summary: String {
            if let error { return error }
            let text = ChatPrompt.summary(content)
            if text.isEmpty, content.contains(where: { $0["type"]?.string == "audio" }) {
                return "Audio excerpt"
            }
            return text
        }

        init(item: JSONValue, status: String?) {
            let result = item["result"]
            let envelope = Self.mediaEnvelope(result)
            content = CodexStreamParser.extractMCPContent(envelope ?? result)
            error = item["error"]?["message"]?.string ?? item["error"]?.string
            ok = status != "failed" && error == nil && !Self.failed(result) && !Self.failed(envelope)
        }

        private static func failed(_ result: JSONValue?) -> Bool {
            result?["isError"]?.bool == true || result?["is_error"]?.bool == true
        }

        /// Some Codex transports serialize the entire multimodal result into a single text
        /// block. Unwrap one layer only, leaving ordinary JSON tool output alone.
        private static func mediaEnvelope(_ result: JSONValue?) -> JSONValue? {
            let blocks = result?["content"]?.array
            let text = result?.string ?? (blocks?.count == 1 ? blocks?.first?["text"]?.string : nil)
            guard let text, text.utf8.count <= 16 * 1024 * 1024,
                text.first(where: { !$0.isWhitespace }) == "{", text.contains(#""content""#),
                let decoded = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)),
                let content = decoded["content"]?.array,
                content.contains(where: { block in
                    let kind = block["type"]?.string
                    return (kind == "image" || kind == "audio")
                        && (block["data"]?.string != nil || block["source"]?["data"]?.string != nil)
                })
            else { return nil }
            return decoded
        }
    }

    private mutating func handlePlanTool(id: String, argsObj: [String: JSONValue], finished: Bool) -> [ChatEvent] {
        var out: [ChatEvent] = []
        if !tools.plans.contains(id), let p = try? ChatPlan.parse(argsObj) {
            tools.plans.insert(id)
            out.append(.plan(p))
        }
        if finished { tools.plans.remove(id) }
        return out
    }

    private mutating func handleChoiceTool(
        item: JSONValue, id: String, argsObj: [String: JSONValue], status: String?, finished: Bool
    ) -> [ChatEvent] {
        if !argsObj.isEmpty || tools.choices[id] == nil { tools.choices[id] = argsObj }
        guard finished else { return [] }
        tools.finished.insert(id)
        let input = tools.choices.removeValue(forKey: id) ?? argsObj
        let result = ToolResult(item: item, status: status)
        if result.ok, let c = try? ChatChoice.parse(id: id, input: input) { return [.choice(c)] }
        return [
            .toolStart(id: id, name: ChatChoice.toolName, input: ChatPrompt.compact(.object(input))),
            .toolEnd(id: id, ok: false, summary: result.summary, image: nil),
        ]
    }

    private mutating func feedCommand(_ item: JSONValue, id: String, completed: Bool, now: Date) -> [ChatEvent] {
        let status = item["status"]?.string
        let finished = completed || status == "completed" || status == "failed" || status == "declined"
        let input = ChatPrompt.compact(["command": .string(item["command"]?.string ?? "")])
        let exitCode = item["exit_code"]?.double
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
        emitTool(id: id, name: name, input: input, finished: finished, now: now) {
            .toolEnd(id: id, ok: ok, summary: summary, image: nil)
        }
    }

    private mutating func emitTool(
        id: String, name: String, input: @autoclosure () -> String, finished: Bool, now: Date,
        completion: () -> ChatEvent
    ) -> [ChatEvent] {
        guard !tools.finished.contains(id) else { return [] }
        var out: [ChatEvent] = []
        if timing.startTool(id, at: now) {
            out.append(.toolStart(id: id, name: name, input: input()))
        }
        if finished {
            tools.finished.insert(id)
            timing.endTool(id, at: now)
            out.append(completion())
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
                case "audio":
                    // Only the presence of audio belongs in the transcript, never its bytes.
                    out.append(["type": "audio"])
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
