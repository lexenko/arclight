import Foundation

struct OpenAIStreamAssembler {
    private struct ToolCall {
        var id = ""
        var name = ""
        var arguments = ""
    }

    private(set) var message = StreamedMessage()
    private(set) var done = false
    private var reasoning = ""
    private var text = ""
    private var calls: [Int: ToolCall] = [:]
    private var lastToolIndex: Int?
    private var finishReason: String?

    var completed: Bool { done || finishReason != nil }

    mutating func markDone() {
        done = true
    }

    mutating func feed(payload: String, errorEvent: Bool = false) throws -> [ChatEvent] {
        guard let data = payload.data(using: .utf8),
            let value = try? JSONDecoder().decode(JSONValue.self, from: data)
        else {
            if errorEvent { throw ChatAPIError.stream(payload) }
            throw ChatAPIError.stream("the AI service sent unreadable stream data")
        }
        return try feed(value, errorEvent: errorEvent, raw: payload)
    }

    mutating func feed(_ event: JSONValue, errorEvent: Bool = false, raw: String = "") throws -> [ChatEvent] {
        if errorEvent {
            let detail = OpenAIChatStream.errorMessage(event)
            throw ChatAPIError.stream(detail == "unknown error" ? String(raw.prefix(300)) : detail)
        }
        if let error = event["error"], error != .null {
            throw ChatAPIError.stream(OpenAIChatStream.errorMessage(error))
        }
        if event["object"]?.string == "error"
            || (event["type"]?.string == "error" && event["message"] != nil)
        {
            throw ChatAPIError.stream(OpenAIChatStream.errorMessage(event))
        }
        if let model = event["model"]?.string, !model.isEmpty { message.model = model }
        if let usage = event["usage"], usage != .null, usage.object != nil {
            message.usage = Self.tokens(from: usage)
        }
        if event["done"]?.bool == true, finishReason == nil { finishReason = "stop" }
        guard let choices = event["choices"]?.array else { return [] }
        var events: [ChatEvent] = []
        for choice in choices where (choice["index"]?.double.map(Int.init) ?? 0) == 0 {
            if let finish = choice["finish_reason"], finish != .null, let reason = finish.string, !reason.isEmpty {
                finishReason = reason
            }
            guard let delta = choice["delta"] ?? choice["message"], delta.object != nil else { continue }
            if let thinking = Self.reasoningDelta(delta), !thinking.isEmpty {
                reasoning += thinking
                events.append(.thinking(thinking))
            }
            if let content = delta["content"], content != .null {
                if let piece = content.string {
                    if !piece.isEmpty {
                        text += piece
                        events.append(.text(piece))
                    }
                } else if let parts = content.array {
                    for part in parts {
                        if let piece = part["text"]?.string ?? part.string, !piece.isEmpty {
                            text += piece
                            events.append(.text(piece))
                        }
                    }
                }
            }
            if let refusal = delta["refusal"]?.string, !refusal.isEmpty {
                text += refusal
                events.append(.text(refusal))
            }
            if let toolCalls = delta["tool_calls"]?.array, !toolCalls.isEmpty {
                for (position, toolCall) in toolCalls.enumerated() {
                    try mergeToolCall(toolCall, position: position, count: toolCalls.count)
                }
            } else if let functionCall = delta["function_call"], functionCall.object != nil {
                try mergeToolCall(["function": functionCall], position: 0, count: 1)
            }
        }
        return events
    }

    private mutating func mergeToolCall(_ raw: JSONValue, position: Int, count: Int) throws {
        let incomingID = raw["id"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let function = raw["function"]?.object != nil ? raw["function"]! : raw
        let incomingName = function["name"]?.string ?? ""
        let arguments = function["arguments"]
        let index: Int
        if let rawIndex = raw["index"]?.double {
            guard let n = Int(exactly: rawIndex), (0...65535).contains(n) else {
                throw ChatAPIError.stream("Invalid tool index")
            }
            index = n
        } else if !incomingID.isEmpty, let existing = calls.first(where: { $0.value.id == incomingID })?.key {
            index = existing
        } else if count > 1 {
            index = position
        } else if !incomingID.isEmpty {
            if let last = lastToolIndex, calls[last]?.id.isEmpty == true {
                index = last
            } else {
                index = (calls.keys.max() ?? -1) + 1
            }
        } else if let last = lastToolIndex {
            index = last
        } else {
            index = position
        }
        var call = calls[index] ?? ToolCall()
        if call.id.isEmpty && !incomingID.isEmpty { call.id = incomingID }
        Self.mergeName(&call.name, incomingName)
        switch arguments {
        case .string(let fragment):
            call.arguments += fragment
        case .object, .array, .number, .bool:
            if let arguments { call.arguments = ChatPrompt.compact(arguments) }
        default:
            break
        }
        calls[index] = call
        lastToolIndex = index
    }

    private static func mergeName(_ current: inout String, _ incoming: String) {
        guard !incoming.isEmpty else { return }
        if current.isEmpty || incoming == current {
            current = incoming
        } else if incoming.hasPrefix(current) {
            current = incoming
        } else if current.hasSuffix(incoming) {
            return
        } else {
            current += incoming
        }
    }

    private static func reasoningDelta(_ delta: JSONValue) -> String? {
        for key in ["reasoning_content", "reasoning", "thinking"] {
            if let value = delta[key] {
                if let text = value.string, !text.isEmpty { return text }
                if let parts = value.array {
                    let joined = parts.compactMap { $0["text"]?.string ?? $0.string }.joined()
                    if !joined.isEmpty { return joined }
                }
            }
        }
        if let details = delta["reasoning_details"]?.array {
            let joined = details.compactMap { $0["text"]?.string ?? $0["summary"]?.string }.joined()
            if !joined.isEmpty { return joined }
        }
        return nil
    }

    private static func tokens(from usage: JSONValue) -> ChatTokens {
        func count(_ value: JSONValue?) -> Int? {
            guard let raw = value?.double, let n = Int(exactly: raw), (0...Int(Int32.max)).contains(n) else {
                return nil
            }
            return n
        }
        func int(_ key: String) -> Int? { count(usage[key]) }
        let promptRaw = int("prompt_tokens")
        let prompt = promptRaw ?? int("input_tokens") ?? 0
        let completion = int("completion_tokens") ?? int("output_tokens") ?? 0
        let details = usage["prompt_tokens_details"]
        let cached =
            count(details?["cached_tokens"])
            ?? int("cache_read_input_tokens") ?? int("prompt_cache_hit_tokens") ?? 0
        let cacheWrite =
            count(details?["cache_write_tokens"])
            ?? int("cache_creation_input_tokens") ?? 0
        let input = promptRaw != nil ? max(0, prompt - cached - cacheWrite) : prompt
        return ChatTokens(input: input, output: completion, cacheRead: cached, cacheWrite: cacheWrite)
    }

    mutating func finish() throws -> StreamedMessage {
        guard completed else {
            throw ChatAPIError.stream("the connection closed before the reply finished")
        }
        let rawFinish = finishReason?.lowercased()
        if rawFinish == "error" {
            throw ChatAPIError.stream("the AI service reported an error")
        }
        if !calls.isEmpty,
            !["tool_calls", "function_call", "tool_use", "stop", "length", "max_tokens", "content_filter", "refusal"]
                .contains(rawFinish ?? "")
        {
            throw ChatAPIError.stream("The server did not confirm the end of the tool call.")
        }
        let truncated = rawFinish == "length" || rawFinish == "max_tokens"
        let refused = rawFinish == "content_filter" || rawFinish == "refusal"
        var content: [JSONValue] = []
        if !reasoning.isEmpty {
            content.append(["type": "thinking", "thinking": .string(reasoning)])
        }
        if !text.isEmpty {
            content.append(["type": "text", "text": .string(text)])
        }
        var invalid = message.invalidToolInputs
        if !calls.isEmpty {
            for index in calls.keys.sorted() {
                guard let call = calls[index] else { continue }
                let id = call.id.isEmpty ? "call_\(UUID().uuidString)" : call.id
                let rawArguments = call.arguments.trimmingCharacters(in: .whitespacesAndNewlines)
                var input: [String: JSONValue] = [:]
                var valid = !call.name.isEmpty && !truncated && !refused
                if rawArguments.isEmpty {
                    input = [:]
                } else if let data = rawArguments.data(using: .utf8),
                    let value = try? JSONDecoder().decode(JSONValue.self, from: data),
                    let object = value.object
                {
                    input = object
                } else {
                    valid = false
                }
                if !valid {
                    invalid.insert(id)
                    input = [:]
                }
                content.append([
                    "type": "tool_use",
                    "id": .string(id),
                    "name": .string(call.name),
                    "input": .object(input),
                ])
            }
        }
        message.content = content
        message.invalidToolInputs = invalid
        if truncated {
            message.stopReason = "max_tokens"
        } else if refused {
            message.stopReason = "refusal"
            message.stopDetails = [
                "type": "refusal", "category": .string(rawFinish ?? "content_filter"),
            ]
        } else if rawFinish == "tool_calls" || rawFinish == "function_call" || rawFinish == "tool_use" {
            message.stopReason = "tool_use"
        } else if rawFinish == "pause_turn" {
            message.stopReason = "pause_turn"
        } else {
            message.stopReason = calls.isEmpty ? "end_turn" : "tool_use"
        }
        return message
    }
}
