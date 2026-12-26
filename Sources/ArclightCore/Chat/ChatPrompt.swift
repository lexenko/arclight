import ArclightPrompts
import Foundation

public enum ChatPrompt {
    public static let identity = Prompt.text("Constitution/Identity")
    public static let principles = Prompt.text("Constitution/Principles")
    public static let constitution = [identity, principles].joined(separator: "\n\n")
    public static let studio = Prompt.text("Runtime/Orchestration/studio")
    public static let workflowSummary = Prompt.text("Runtime/Capabilities/workflow")

    public static func system(instructions: String, projectPath: String) -> String {
        let trimmed = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = trimmed.isEmpty || trimmed == workflowSummary ? workflowSummary : workflowSummary + "\n" + trimmed
        return Prompt.text(
            "Runtime/system",
            ["constitution": constitution, "project": projectPath, "art": ArtDirection.standard, "workflow": notes])
    }

    public static func modelGuidance(_ model: String, acp: Bool) -> String? {
        let name = model.lowercased()
        let needsSteps = ["qwen", "deepseek", "llama", "mistral", "gemma", "gpt-oss"].contains { name.contains($0) }
        guard needsSteps || acp else { return nil }
        let reminder =
            Prompt.text("Runtime/Providers/reminder")
        guard needsSteps else { return reminder }
        return reminder + " " + Prompt.text("Runtime/Providers/targeted-edit")
    }

    public static let webTools: [JSONValue] = [
        ["type": "web_search_20260318", "name": "web_search", "max_uses": 5],
        ["type": "web_fetch_20260209", "name": "web_fetch", "max_uses": 5],
    ]

    public struct RequestStyle: Equatable, Sendable {
        public var modelID: String
        public var maxTokens: Int
        public var includeThinking: Bool
        public var includeEffort: Bool
        public var includeCacheControl: Bool
        public var eagerInputStreaming: Bool
        public var serverFallback: Bool

        public init(
            modelID: String, maxTokens: Int = 64000, includeThinking: Bool = true, includeEffort: Bool = true,
            includeCacheControl: Bool = true, eagerInputStreaming: Bool = true, serverFallback: Bool = false
        ) {
            self.modelID = modelID
            self.maxTokens = maxTokens
            self.includeThinking = includeThinking
            self.includeEffort = includeEffort
            self.includeCacheControl = includeCacheControl
            self.eagerInputStreaming = eagerInputStreaming
            self.serverFallback = serverFallback
        }

        public static func anthropic(_ model: ChatModel) -> RequestStyle {
            RequestStyle(
                modelID: model.rawValue, maxTokens: 64000, includeThinking: true, includeEffort: true,
                includeCacheControl: true, eagerInputStreaming: true, serverFallback: model.hasServerFallback)
        }

        public static func gateway(modelID: String, option: GatewayModelOption?) -> RequestStyle {
            let isAnthropic = modelID.hasPrefix("anthropic/")
            let rawMax = option?.maxTokens ?? (isAnthropic ? 64000 : 16384)
            let clampedMax = min(64000, max(4096, rawMax))
            let effortModels =
                modelID.hasPrefix("anthropic/claude-opus-5") || modelID.hasPrefix("anthropic/claude-sonnet-5")
                || modelID.hasPrefix("anthropic/claude-sonnet-4.6")
            return RequestStyle(
                modelID: modelID, maxTokens: clampedMax,
                includeThinking: option?.supportsReasoning ?? isAnthropic,
                includeEffort: option?.supportsEffort ?? effortModels,
                includeCacheControl: option?.supportsExplicitCaching ?? isAnthropic,
                eagerInputStreaming: false, serverFallback: false)
        }
    }

    public static func request(
        model: ChatModel, effort: ChatEffort, system: String, tools: [MCPToolInfo], messages: [JSONValue],
        web: Bool = false
    ) -> (body: JSONValue, beta: [String]) {
        request(style: .anthropic(model), effort: effort, system: system, tools: tools, messages: messages, web: web)
    }

    public static func request(
        style: RequestStyle, effort: ChatEffort, system: String, tools: [MCPToolInfo], messages: [JSONValue],
        web: Bool = false
    ) -> (body: JSONValue, beta: [String]) {
        let mappedTools = tools.filter { $0.name != ChatChoice.toolName && $0.name != ChatPlan.toolName }.sorted {
            $0.name < $1.name
        }.map { tool($0, eager: style.eagerInputStreaming) }
        var body: [String: JSONValue] = [
            "model": .string(style.modelID),
            "max_tokens": .number(Double(style.maxTokens)),
            "stream": true,
            "system": [["type": "text", "text": .string(system)]],
            "tools": .array(mappedTools + [ChatChoice.tool, ChatPlan.tool] + (web ? webTools : [])),
            "messages": .array(messages),
        ]
        if style.includeThinking && style.includeEffort {
            body["thinking"] = ["type": "adaptive", "display": "summarized"]
            body["output_config"] = ["effort": .string(effort.rawValue)]
        }
        if style.includeCacheControl {
            body["cache_control"] = ["type": "ephemeral"]
        }
        var beta: [String] = []
        if style.serverFallback {
            body["fallbacks"] = "default"
            beta.append("server-side-fallback-2026-07-01")
        }
        return (.object(body), beta)
    }

    static func tool(_ t: MCPToolInfo, eager: Bool = true) -> JSONValue {
        var schema = t.inputSchema.object ?? [:]
        if schema["type"] == nil { schema["type"] = "object" }
        var obj: [String: JSONValue] = [
            "name": .string(t.name), "description": .string(t.description), "input_schema": .object(schema),
        ]
        if eager { obj["eager_input_streaming"] = true }
        return .object(obj)
    }

    public static func toolContent(_ mcp: [JSONValue]) -> [JSONValue] {
        let out: [JSONValue] = mcp.map { b in
            switch b["type"]?.string {
            case "text":
                return ["type": "text", "text": .string(b["text"]?.string ?? "")]
            case "image":
                return [
                    "type": "image",
                    "source": [
                        "type": "base64", "media_type": .string(b["mimeType"]?.string ?? "image/png"),
                        "data": .string(b["data"]?.string ?? ""),
                    ],
                ]
            default:
                return ["type": "text", "text": .string(compact(b))]
            }
        }
        return out.isEmpty ? [["type": "text", "text": "(no output)"]] : out
    }

    public static func summary(_ mcp: [JSONValue], limit: Int = 400) -> String {
        let s = mcp.compactMap { $0["type"]?.string == "text" ? $0["text"]?.string : nil }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.count > limit ? String(s.prefix(limit)) + "…" : s
    }

    public static func firstImage(_ mcp: [JSONValue]) -> Data? {
        mcp.first { $0["type"]?.string == "image" }?["data"]?.string.flatMap { Data(base64Encoded: $0) }
    }

    public static func compact(_ v: JSONValue) -> String {
        JSONFormat.compactString(v) ?? ""
    }

    static func declined(_ details: JSONValue?) -> String {
        if let c = details?["category"]?.string { return "The model declined this request (\(c))." }
        return "The model declined this request."
    }

    public static func directionNote(_ stages: [ChatChoice.Stage]) -> String {
        stages.isEmpty
            ? Prompt.text("Runtime/Orchestration/direct")
            : Prompt.text("Runtime/Orchestration/stages", ["stages": stages.map(\.rawValue).joined(separator: ", ")])
    }

    public static func projectNote(_ notes: String?) -> String? {
        notes.map {
            Prompt.text("Runtime/Orchestration/notes", ["notes": $0])
        }
    }

    public static func soundNote(_ notes: String?) -> String? {
        notes.map { "<sound>\n\($0)\n</sound>" }
    }

    public static func styleNote(_ style: StyleProfile?, project: URL, library: [StyleProfile] = []) -> String? {
        if let style, !style.isEmpty {
            let assets = project.appendingPathComponent(ProjectLayout.assets)
            let block = style.promptBlock(projectAssetsURL: assets)
            guard !block.isEmpty else { return nil }
            return Prompt.text("Runtime/Orchestration/style", ["style": block])
        }
        guard !library.isEmpty else { return nil }
        let list = library.prefix(8).map { p -> String in
            let desc = p.summary.isEmpty ? p.medium : p.summary
            return "- \(p.id) — \(p.name)" + (desc.isEmpty ? "" : ": \(desc.prefix(120))")
        }.joined(separator: "\n")
        return Prompt.text("Runtime/Orchestration/style-library", ["styles": list])
    }

    public static func projectScenesNote(_ scenes: [String]) -> String? {
        guard !scenes.isEmpty else { return nil }
        return
            Prompt.text("Runtime/Orchestration/scenes", ["scenes": scenes.joined(separator: ", ")])
    }

    public static func editorNote(
        workspace: String, target: String?, selection: [String], time: Double?
    ) -> String {
        var parts = ["workspace: \(workspace)"]
        if let target { parts.append("open: \(target)") }
        if !selection.isEmpty { parts.append("selected: \(selection.joined(separator: ", "))") }
        if let time { parts.append(String(format: "playhead: %.2fs", time)) }
        return "<editor>" + parts.joined(separator: " · ") + "</editor>"
    }
}
