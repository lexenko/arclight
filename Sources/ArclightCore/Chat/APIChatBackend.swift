import Foundation

public protocol ChatBackend: AnyObject {
    var history: [JSONValue] { get }
    var cliSession: String? { get }
    func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void) async throws
    func resolveApproval(_ id: String, option: String?)
    func close()
}

extension ChatBackend {
    public func send(_ text: String, context: String?, onEvent: @escaping @Sendable (ChatEvent) -> Void) async throws {
        try await send(text, attachments: [], context: context, onEvent: onEvent)
    }

    public func resolveApproval(_ id: String, option: String?) {}
}

public protocol ChatToolRunner: AnyObject, Sendable {
    var tools: [MCPToolInfo] { get }
    var instructions: String { get }
    func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> (content: [JSONValue], isError: Bool)
}

extension MCPStdioClient: ChatToolRunner {}

public final class APIChatBackend: ChatBackend, @unchecked Sendable {
    public private(set) var history: [JSONValue]
    public var cliSession: String? { nil }

    let client: MessageStreaming
    let runner: ChatToolRunner
    var requestStyle: ChatPrompt.RequestStyle
    let gatewayOption: GatewayModelOption?
    let effort: ChatEffort
    let system: String
    var maxRounds = 40
    var web: Bool
    var retryDelays: [Double] = [2, 6, 15]

    public init(
        client: MessageStreaming, runner: ChatToolRunner, model: ChatModel, effort: ChatEffort, projectPath: String,
        history: [JSONValue], web: Bool = false
    ) {
        self.web = web
        self.client = client
        self.runner = runner
        self.requestStyle = .anthropic(model)
        self.gatewayOption = nil
        self.effort = effort
        self.system = ChatPrompt.system(instructions: runner.instructions, projectPath: projectPath)
        self.history = history
    }

    public init(
        client: MessageStreaming, runner: ChatToolRunner, gatewayModel: String, effort: ChatEffort,
        projectPath: String, history: [JSONValue], option: GatewayModelOption? = nil
    ) {
        self.web = false
        self.client = client
        self.runner = runner
        self.requestStyle = .gateway(modelID: gatewayModel, option: option)
        self.gatewayOption = option
        self.effort = effort
        self.system = ChatPrompt.system(instructions: runner.instructions, projectPath: projectPath)
        self.history = history
    }

    public func close() {}

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        var blocks: [JSONValue] = []
        let waiting = Self.unanswered(history)
        if let first = waiting.first {
            blocks.append(["type": "tool_result", "tool_use_id": .string(first), "content": .string(text)])
            for id in waiting.dropFirst() { blocks.append(Self.errorResult(id, "Not asked: one question at a time.")) }
            if let context, !context.isEmpty { blocks.append(["type": "text", "text": .string(context)]) }
            blocks += ChatAttachment.contentBlocks(attachments)
        } else {
            if let context, !context.isEmpty { blocks.append(["type": "text", "text": .string(context)]) }
            blocks += ChatAttachment.contentBlocks(attachments)
            if !text.isEmpty || blocks.isEmpty { blocks.append(["type": "text", "text": .string(text)]) }
        }
        appendUser(blocks)

        for _ in 0..<maxRounds {
            try Task.checkCancellation()
            let msg = try await streamWithRetry(onEvent)
            let calls = msg.content.filter { $0["type"]?.string == "tool_use" }
            switch msg.stopReason {
            case "max_tokens": onEvent(.notice("The reply was cut off (it hit the length limit)."))
            case "refusal": onEvent(.notice(ChatPrompt.declined(msg.stopDetails)))
            default: break
            }
            guard !calls.isEmpty else {
                if !msg.content.isEmpty { appendAssistant(msg.content) }
                if msg.stopReason == "pause_turn", !msg.content.isEmpty { continue }
                return
            }
            let runTools = msg.stopReason == "tool_use"
            // A question sent alongside the render was composed before the model
            // could see the result, even when the render comes first in the batch.
            let changingPreview = calls.contains {
                ["scene_create", "scene_apply", "scene_delete", "render_frames"].contains($0["name"]?.string ?? "")
            }
            var results: [JSONValue] = []
            var cancelled = false
            var asked: ChatChoice?
            for c in calls {
                let id = c["id"]?.string ?? ""
                let name = c["name"]?.string ?? ""
                let input = c["input"]?.object ?? [:]
                if name == ChatChoice.toolName, runTools, !msg.invalidToolInputs.contains(id), !cancelled {
                    if asked != nil {
                        results.append(Self.errorResult(id, "Not asked: one question at a time."))
                        continue
                    }
                    do {
                        let choice = try ChatChoice.parse(id: id, input: input)
                        if choice.options.contains(where: { $0.visual != nil }) {
                            if changingPreview {
                                throw ChatChoiceError(
                                    "Inspect the rendered frames after edits, fix issues, then send ask_choice separately."
                                )
                            }
                            // The local chat server checks the referenced project just as for CLI clients.
                            if runner.tools.contains(where: { $0.name == name }) {
                                let validation = try await runner.call(name, input)
                                if validation.isError { throw ChatChoiceError(ChatPrompt.summary(validation.content)) }
                            }
                        }
                        asked = choice
                    } catch {
                        results.append(Self.errorResult(id, "\(error)"))
                    }
                    continue
                }
                if name == ChatPlan.toolName, runTools, !msg.invalidToolInputs.contains(id), !cancelled {
                    do {
                        onEvent(.plan(try ChatPlan.parse(input)))
                        results.append([
                            "type": "tool_result", "tool_use_id": .string(id), "content": .string(ChatPlan.ack),
                        ])
                    } catch {
                        results.append(Self.errorResult(id, "\(error)"))
                    }
                    continue
                }
                onEvent(.toolStart(id: id, name: name, input: ChatPrompt.compact(.object(input))))
                if cancelled || Task.isCancelled {
                    cancelled = true
                    results.append(Self.errorResult(id, "Stopped by the user before this ran."))
                    onEvent(.toolEnd(id: id, ok: false, summary: "Stopped", image: nil))
                } else if msg.invalidToolInputs.contains(id) || !runTools {
                    let why =
                        runTools
                        ? "The tool input wasn't valid JSON (it may have been cut off). Send it again, smaller if needed."
                        : "Not run: the reply ended before the call was complete."
                    results.append(Self.errorResult(id, why))
                    onEvent(.toolEnd(id: id, ok: false, summary: why, image: nil))
                } else {
                    let (r, event) = await run(id: id, name: name, input: input)
                    results.append(r)
                    onEvent(event)
                }
            }
            appendAssistant(msg.content)
            if let asked, !cancelled {
                if !results.isEmpty { history.append(["role": "user", "content": .array(results)]) }
                onEvent(.choice(asked))
                return
            }
            if let asked {
                results.append(Self.errorResult(asked.id, "Stopped by the user before this ran."))
            }
            history.append(["role": "user", "content": .array(results)])
            if cancelled { throw CancellationError() }
            if !runTools { return }
        }
        onEvent(.notice("Stopped after \(maxRounds) tool rounds. Say “continue” to keep going."))
    }

    private func appendAssistant(_ content: [JSONValue]) {
        if var last = history.last?.object, last["role"]?.string == "assistant" {
            last["content"] = .array((last["content"]?.array ?? []) + content)
            history[history.count - 1] = .object(last)
        } else {
            history.append(["role": "assistant", "content": .array(content)])
        }
    }

    private func appendUser(_ blocks: [JSONValue]) {
        if var last = history.last?.object, last["role"]?.string == "user" {
            var content: [JSONValue]
            if let s = last["content"]?.string {
                content = [["type": "text", "text": .string(s)]]
            } else {
                content = last["content"]?.array ?? []
            }
            content += blocks
            last["content"] = .array(content)
            history[history.count - 1] = .object(last)
        } else {
            history.append(["role": "user", "content": .array(blocks)])
        }
    }

    private func run(id: String, name: String, input: [String: JSONValue]) async -> (JSONValue, ChatEvent) {
        do {
            let (content, isError) = try await runner.call(name, input)
            let summary = ChatPrompt.summary(content)
            var r: [String: JSONValue] = [
                "type": "tool_result", "tool_use_id": .string(id), "content": .array(ChatPrompt.toolContent(content)),
            ]
            if isError { r["is_error"] = true }
            return (.object(r), .toolEnd(id: id, ok: !isError, summary: summary, image: ChatPrompt.firstImage(content)))
        } catch {
            let m = error is CancellationError ? "Stopped by the user while this was running." : "\(error)"
            return (Self.errorResult(id, m), .toolEnd(id: id, ok: false, summary: m, image: nil))
        }
    }

    static func trimOldToolImages(_ history: [JSONValue], keepingRecentRounds: Int = 2) -> [JSONValue] {
        // Draft creation, guide lookups and progress updates between two previews
        // must not evict the first image before the model can compare them.
        let keep = Set(
            history.indices.reversed().lazy.filter { i in
                let m = history[i]
                return m["role"]?.string == "user"
                    && (m["content"]?.array ?? []).contains { block in
                        block["type"]?.string == "tool_result"
                            && block["content"]?.array?.contains { $0["type"]?.string == "image" } == true
                    }
            }.prefix(max(0, keepingRecentRounds)))
        return history.enumerated().map { i, m in
            guard m["role"]?.string == "user", !keep.contains(i), let content = m["content"]?.array else { return m }
            var changed = false
            let trimmed = content.map { block -> JSONValue in
                guard block["type"]?.string == "tool_result", let blocks = block["content"]?.array else { return block }
                var hit = false
                let newBlocks = blocks.map { b -> JSONValue in
                    guard b["type"]?.string == "image" else { return b }
                    hit = true
                    return ["type": "text", "text": .string("[image trimmed from an earlier tool round]")]
                }
                guard hit else { return block }
                changed = true
                var copy = block.object ?? [:]
                copy["content"] = .array(newBlocks)
                return .object(copy)
            }
            guard changed else { return m }
            var copy = m.object ?? [:]
            copy["content"] = .array(trimmed)
            return .object(copy)
        }
    }

    static func unanswered(_ history: [JSONValue]) -> [String] {
        guard let a = history.lastIndex(where: { $0["role"]?.string == "assistant" }) else { return [] }
        let calls = (history[a]["content"]?.array ?? []).filter { $0["type"]?.string == "tool_use" }
            .compactMap { $0["id"]?.string }
        guard !calls.isEmpty else { return [] }
        let answered = Set(
            history[(a + 1)...].flatMap { $0["content"]?.array ?? [] }
                .filter { $0["type"]?.string == "tool_result" }.compactMap { $0["tool_use_id"]?.string })
        return calls.filter { !answered.contains($0) }
    }

    func usage(_ msg: StreamedMessage, seconds: Double) -> ChatUsage? {
        guard let tokens = msg.usage else { return nil }
        let id = msg.model ?? requestStyle.modelID
        let cost =
            gatewayOption?.price.map { ChatPricing.cost($0, tokens: tokens, webSearches: msg.webSearches) }
            ?? ChatPricing.cost(id, tokens: tokens, webSearches: msg.webSearches)
            ?? ChatPricing.cost(requestStyle.modelID, tokens: tokens, webSearches: msg.webSearches)
        return ChatUsage(
            scope: .request, model: id, tokens: tokens, webSearches: msg.webSearches, cost: cost, modelTime: seconds,
            contextWindow: gatewayOption?.contextWindow ?? ChatPricing.contextWindow(id)
                ?? ChatPricing.contextWindow(requestStyle.modelID))
    }

    static func errorResult(_ id: String, _ text: String) -> JSONValue {
        ["type": "tool_result", "tool_use_id": .string(id), "content": .string(text), "is_error": true]
    }

    private func streamWithRetry(_ onEvent: @escaping @Sendable (ChatEvent) -> Void) async throws -> StreamedMessage {
        var attempt = 0
        while true {
            let (body, beta) = ChatPrompt.request(
                style: requestStyle, effort: effort, system: system, tools: runner.tools,
                messages: ChatTranscript.compactHistory(history), web: web)
            do {
                let start = Date()
                let msg = try await client.stream(body, beta: beta, onEvent: onEvent)
                if let u = usage(msg, seconds: Date().timeIntervalSince(start)) { onEvent(.usage(u)) }
                return msg
            } catch ChatAPIError.http(400, let m) where web && m.lowercased().contains("web") {
                web = false
                onEvent(.notice("Web search is turned off for this API key's organization; continuing without it."))
            } catch ChatAPIError.http(400, let m) where !requestStyle.serverFallback && canRelaxOptionalFields(m) {
                requestStyle.includeThinking = false
                requestStyle.includeEffort = false
                requestStyle.includeCacheControl = false
            } catch let e as ChatAPIError where e.retryable && attempt < retryDelays.count {
                onEvent(.notice("The AI service is busy — trying again…"))
                try await Task.sleep(nanoseconds: UInt64(retryDelays[attempt] * 1_000_000_000))
                attempt += 1
            }
        }
    }

    private func canRelaxOptionalFields(_ message: String) -> Bool {
        guard requestStyle.includeThinking || requestStyle.includeEffort || requestStyle.includeCacheControl else {
            return false
        }
        let low = message.lowercased()
        return ["thinking", "output_config", "effort", "cache_control", "unsupported"].contains { low.contains($0) }
    }
}
