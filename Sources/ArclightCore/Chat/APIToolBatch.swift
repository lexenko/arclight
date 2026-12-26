import ArclightPrompts
import Foundation

/// One assistant reply can mix model-local actions with MCP calls. Keep their
/// results together, deferring at most one question for the next user message.
struct APIToolBatch {
    private static let stopped = "Stopped by the user before this ran."
    private static let previewChanges: Set<String> = [
        "scene_create", "scene_apply", "scene_refit", "scene_delete", "render_frames",
    ]

    private struct Call {
        let id: String
        let name: String
        let input: [String: JSONValue]

        init?(_ block: JSONValue) {
            guard block["type"]?.string == "tool_use" else { return nil }
            id = block["id"]?.string ?? ""
            name = block["name"]?.string ?? ""
            input = block["input"]?.object ?? [:]
        }
    }

    struct Reply {
        var results: [JSONValue] = []
        var choice: ChatChoice?

        mutating func cancelChoice() {
            guard let choice else { return }
            results.append(errorResult(choice.id, stopped))
            self.choice = nil
        }
    }

    let complete: Bool
    private let invalid: Set<String>
    private let calls: [Call]

    init?(_ message: StreamedMessage) {
        calls = message.content.compactMap(Call.init)
        guard !calls.isEmpty else { return nil }
        complete = message.stopReason == "tool_use"
        invalid = message.invalidToolInputs
    }

    func run(using runner: ChatToolRunner, onEvent: @Sendable (ChatEvent) -> Void) async -> Reply {
        // A question in the render batch was composed before the model saw
        // those frames, regardless of the order in which the calls arrived.
        let changingPreview = calls.contains { Self.previewChanges.contains($0.name) }
        var reply = Reply()
        for call in calls {
            let ready = complete && !invalid.contains(call.id)
            if ready && !Task.isCancelled {
                do {
                    switch call.name {
                    case ChatChoice.toolName:
                        if reply.choice == nil {
                            reply.choice = try await choice(call, changingPreview: changingPreview, runner: runner)
                        } else {
                            reply.results.append(Self.extraQuestion(call.id))
                        }
                        continue
                    case ChatPlan.toolName:
                        onEvent(.plan(try ChatPlan.parse(call.input)))
                        reply.results.append([
                            "type": "tool_result", "tool_use_id": .string(call.id), "content": .string(ChatPlan.ack),
                        ])
                        continue
                    default: break
                    }
                } catch {
                    reply.results.append(Self.errorResult(call.id, "\(error)"))
                    continue
                }
            }
            onEvent(.toolStart(id: call.id, name: call.name, input: ChatPrompt.compact(.object(call.input))))
            let (result, event) = await tool(call, ready: ready, runner: runner)
            reply.results.append(result)
            onEvent(event)
        }
        return reply
    }

    private func choice(_ call: Call, changingPreview: Bool, runner: ChatToolRunner) async throws -> ChatChoice {
        let choice = try ChatChoice.parse(id: call.id, input: call.input)
        guard choice.options.contains(where: { $0.visual != nil }) else { return choice }
        if changingPreview {
            throw ChatChoiceError(Prompt.text("Runtime/Orchestration/verify-choice"))
        }
        if runner.tools.contains(where: { $0.name == call.name }) {
            let validation = try await runner.call(call.name, call.input)
            if validation.isError { throw ChatChoiceError(ChatPrompt.summary(validation.content)) }
        }
        return choice
    }

    private func tool(_ call: Call, ready: Bool, runner: ChatToolRunner) async -> (JSONValue, ChatEvent) {
        func failure(_ reason: String, summary: String? = nil) -> (JSONValue, ChatEvent) {
            (
                Self.errorResult(call.id, reason),
                .toolEnd(id: call.id, ok: false, summary: summary ?? reason, image: nil)
            )
        }
        if Task.isCancelled { return failure(Self.stopped, summary: "Stopped") }
        guard ready else {
            return failure(
                complete
                    ? Prompt.text("Runtime/Orchestration/incomplete-call")
                    : "Not run: the reply ended before the call was complete.")
        }
        do {
            let (content, isError) = try await runner.call(call.name, call.input)
            var result: [String: JSONValue] = [
                "type": "tool_result", "tool_use_id": .string(call.id),
                "content": .array(ChatPrompt.toolContent(content)),
            ]
            if isError { result["is_error"] = true }
            let event = ChatEvent.toolEnd(
                id: call.id, ok: !isError, summary: ChatPrompt.summary(content), image: ChatPrompt.firstImage(content))
            return (.object(result), event)
        } catch {
            return failure(error is CancellationError ? "Stopped by the user while this was running." : "\(error)")
        }
    }

    static func extraQuestion(_ id: String) -> JSONValue {
        errorResult(id, "Not asked: one question at a time.")
    }

    private static func errorResult(_ id: String, _ text: String) -> JSONValue {
        ["type": "tool_result", "tool_use_id": .string(id), "content": .string(text), "is_error": true]
    }
}
