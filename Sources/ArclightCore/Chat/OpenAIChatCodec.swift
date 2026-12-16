import Foundation

struct ChatCompletionOptions {
    var includeUsage = true
    var maxTokensField = "max_tokens"
}

extension OpenAIChatStream {
    static func translate(_ body: JSONValue, options: ChatCompletionOptions = ChatCompletionOptions()) -> JSONValue {
        var out: [String: JSONValue] = [
            "stream": true,
            "messages": .array(translateMessages(body)),
        ]
        if let model = body["model"]?.string, !model.isEmpty { out["model"] = .string(model) }
        if let maxTokens = body["max_tokens"], maxTokens != .null {
            out[options.maxTokensField] = maxTokens
        }
        if options.includeUsage {
            out["stream_options"] = ["include_usage": true]
        }
        if let tools = body["tools"]?.array {
            let mapped = tools.compactMap(translateTool)
            if !mapped.isEmpty { out["tools"] = .array(mapped) }
        }
        return .object(out)
    }

    private static func translateMessages(_ body: JSONValue) -> [JSONValue] {
        var messages: [JSONValue] = []
        let system = systemText(body["system"])
        if !system.isEmpty {
            messages.append(["role": "system", "content": .string(system)])
        }
        for message in body["messages"]?.array ?? [] {
            messages.append(contentsOf: translateMessage(message))
        }
        return messages
    }

    private static func systemText(_ value: JSONValue?) -> String {
        guard let value else { return "" }
        if let text = value.string { return text }
        guard let blocks = value.array else { return "" }
        return blocks.compactMap { block -> String? in
            if let text = block.string { return text }
            guard block["type"]?.string == "text" || block["text"] != nil else { return nil }
            return block["text"]?.string
        }.joined(separator: "\n\n")
    }

    private static func translateTool(_ tool: JSONValue) -> JSONValue? {
        guard let name = tool["name"]?.string, !name.isEmpty, var schema = tool["input_schema"]?.object else {
            return nil
        }
        if schema["type"] == nil { schema["type"] = "object" }
        var function: [String: JSONValue] = [
            "name": .string(name),
            "parameters": .object(schema),
        ]
        if let description = tool["description"]?.string {
            function["description"] = .string(description)
        }
        return [
            "type": "function",
            "function": .object(function),
        ]
    }

    private static func translateMessage(_ message: JSONValue) -> [JSONValue] {
        let role = message["role"]?.string ?? "user"
        let content = message["content"]
        switch role {
        case "system":
            let text = systemText(content)
            return text.isEmpty ? [] : [["role": "system", "content": .string(text)]]
        case "assistant":
            return translateAssistant(content)
        default:
            return translateUser(content)
        }
    }

    private static func translateUser(_ content: JSONValue?) -> [JSONValue] {
        guard let content else { return [] }
        if let text = content.string {
            return text.isEmpty ? [] : [["role": "user", "content": .string(text)]]
        }
        guard let blocks = content.array else { return [] }
        var out: [JSONValue] = []
        var toolImageParts: [JSONValue] = []
        var regularParts: [JSONValue] = []
        var hasImagePart = false
        for block in blocks {
            switch block["type"]?.string {
            case "text":
                let text = block["text"]?.string ?? ""
                if !text.isEmpty { regularParts.append(["type": "text", "text": .string(text)]) }
            case "image":
                if let part = imagePart(block) {
                    regularParts.append(part)
                    hasImagePart = true
                }
            case "document":
                let text = documentPlaceholder(block)
                if !text.isEmpty { regularParts.append(["type": "text", "text": .string(text)]) }
            case "tool_result":
                let id = block["tool_use_id"]?.string ?? ""
                let isError = block["is_error"]?.bool ?? false
                let result = toolResultText(block["content"], id: id, isError: isError, imageParts: &toolImageParts)
                out.append(["role": "tool", "tool_call_id": .string(id), "content": .string(result)])
            default:
                if let text = block["text"]?.string, !text.isEmpty {
                    regularParts.append(["type": "text", "text": .string(text)])
                }
            }
        }
        if !toolImageParts.isEmpty || hasImagePart {
            let parts = toolImageParts + regularParts
            if !parts.isEmpty { out.append(["role": "user", "content": .array(parts)]) }
        } else if !regularParts.isEmpty {
            let text = regularParts.compactMap { $0["text"]?.string }.joined(separator: "\n\n")
            if !text.isEmpty { out.append(["role": "user", "content": .string(text)]) }
        }
        return out
    }

    private static func translateAssistant(_ content: JSONValue?) -> [JSONValue] {
        guard let content else { return [] }
        if let text = content.string {
            return text.isEmpty ? [] : [["role": "assistant", "content": .string(text)]]
        }
        guard let blocks = content.array else { return [] }
        var textParts: [String] = []
        var calls: [JSONValue] = []
        for block in blocks {
            switch block["type"]?.string {
            case "text":
                if let text = block["text"]?.string, !text.isEmpty { textParts.append(text) }
            case "tool_use":
                guard let name = block["name"]?.string, !name.isEmpty else { continue }
                let id = block["id"]?.string ?? ""
                let input = block["input"] ?? [:]
                let arguments: String
                if let text = input.string, !text.isEmpty {
                    arguments = text
                } else if input.object != nil {
                    arguments = ChatPrompt.compact(input)
                } else {
                    arguments = "{}"
                }
                calls.append([
                    "id": .string(id),
                    "type": "function",
                    "function": [
                        "name": .string(name),
                        "arguments": .string(arguments),
                    ],
                ])
            case "thinking", "redacted_thinking", "server_tool_use", "web_search_tool_result",
                "web_fetch_tool_result":
                break
            default:
                if let text = block["text"]?.string, !text.isEmpty { textParts.append(text) }
            }
        }
        guard !textParts.isEmpty || !calls.isEmpty else { return [] }
        var message: [String: JSONValue] = ["role": "assistant"]
        message["content"] = textParts.isEmpty ? .null : .string(textParts.joined(separator: "\n\n"))
        if !calls.isEmpty { message["tool_calls"] = .array(calls) }
        return [.object(message)]
    }

    private static func imagePart(_ block: JSONValue) -> JSONValue? {
        if let source = block["source"] {
            if let url = source["url"]?.string, !url.isEmpty {
                return imageURLPart(url)
            }
            if let sourceString = source.string, !sourceString.isEmpty {
                return imageURLPart(sourceString)
            }
            if let data = source["data"]?.string, !data.isEmpty {
                let mediaType = source["media_type"]?.string ?? "image/png"
                return imageURLPart("data:\(mediaType);base64,\(data)")
            }
        }
        if let url = block["image_url"] {
            if let s = url.string, !s.isEmpty { return imageURLPart(s) }
            if let s = url["url"]?.string, !s.isEmpty { return imageURLPart(s) }
        }
        return nil
    }

    private static func imageURLPart(_ url: String) -> JSONValue {
        ["type": "image_url", "image_url": ["url": .string(url)]]
    }

    private static func documentPlaceholder(_ block: JSONValue) -> String {
        let title = block["title"]?.string ?? "document"
        if let source = block["source"] {
            if let text = source["data"]?.string, source["type"]?.string == "text" {
                return "<document title=\"\(title)\">\n\(text)\n</document>"
            }
            if let blocks = source["content"]?.array {
                let text = blocks.compactMap { $0["text"]?.string }.joined(separator: "\n")
                if !text.isEmpty { return "<document title=\"\(title)\">\n\(text)\n</document>" }
            }
            let mediaType = source["media_type"]?.string ?? "application/pdf"
            return
                "[Attachment \"\(title)\" (\(mediaType)) is not inlined on this OpenAI-compatible endpoint; use its saved path from the attachment notes if you need to inspect it.]"
        }
        return "[Attachment \"\(title)\" is not inlined on this OpenAI-compatible endpoint.]"
    }

    private static func toolResultText(
        _ content: JSONValue?, id: String, isError: Bool, imageParts: inout [JSONValue]
    ) -> String {
        var pieces: [String] = []
        let imagesBefore = imageParts.count
        if let text = content?.string {
            if !text.isEmpty { pieces.append(text) }
        } else if let blocks = content?.array {
            for block in blocks {
                switch block["type"]?.string {
                case "text":
                    if let text = block["text"]?.string, !text.isEmpty { pieces.append(text) }
                case "image":
                    if let part = imagePart(block) {
                        imageParts.append([
                            "type": "text", "text": .string("Image from tool call \(id):"),
                        ])
                        imageParts.append(part)
                    }
                case "document":
                    let text = documentPlaceholder(block)
                    if !text.isEmpty { pieces.append(text) }
                default:
                    if let text = block["text"]?.string, !text.isEmpty {
                        pieces.append(text)
                    } else {
                        let compact = ChatPrompt.compact(block)
                        if !compact.isEmpty, compact != "{}" { pieces.append(compact) }
                    }
                }
            }
        } else if let content, content != .null {
            let compact = ChatPrompt.compact(content)
            if !compact.isEmpty { pieces.append(compact) }
        }
        var text = pieces.joined(separator: "\n")
        if text.isEmpty && imageParts.count > imagesBefore { text = "[image output]" }
        if isError { text = text.isEmpty ? "Error" : "Error: \(text)" }
        return text.isEmpty ? "(no output)" : text
    }

    static func errorMessage(from data: Data) -> String {
        if let value = try? JSONDecoder().decode(JSONValue.self, from: data) {
            let message = errorMessage(value)
            if message != "unknown error" { return message }
        }
        let raw = String(decoding: data.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "empty response" : raw
    }

    static func errorMessage(_ value: JSONValue?) -> String {
        guard let value, value != .null else { return "unknown error" }
        if let text = value.string, !text.isEmpty { return text }
        if let message = value["message"]?.string, !message.isEmpty { return message }
        if let error = value["error"], error != .null {
            let nested = errorMessage(error)
            if nested != "unknown error" { return nested }
        }
        if let detail = value["detail"] {
            if let text = detail.string, !text.isEmpty { return text }
        }
        let compact = ChatPrompt.compact(value)
        if !compact.isEmpty, compact != "{}", compact != "null" {
            return String(compact.prefix(300))
        }
        return "unknown error"
    }
}
