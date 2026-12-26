import ArclightCore
import Foundation

extension ChatController {
    var firstCut: Bool {
        get { transcript.firstCut == true }
        set {
            if !newValue { firstCutPermissions = FirstCutPermissions() }
            transcript.firstCut = newValue
            persist()
        }
    }

    func answer(_ choice: ChatChoice, picked: [String], comment: String) {
        guard transcript.pendingChoice?.id == choice.id else { return }
        let notes = frameNotes.notes(for: choice)
        // The card preselects a sole option. Sending frame comments isn't approval of that board.
        let selection = choice.options.count == 1 && !notes.isEmpty ? [] : picked
        let a = ChatChoice.Answer(picked: selection, comment: comment, frameNotes: notes)
        let connection = running ? nil : noteBackendSwitch()
        transcript.answer(choice.id, a)
        transcript.plan?.waiting = false
        let text = choice.resultText(a)
        if let connection {
            persist()
            run(text, answering: choice.id, connection: connection)
        } else {
            pendingChoiceReply = (choice.id, text)
            revision += 1
            persist()
        }
    }

    func run(
        _ text: String, attachments: [ChatAttachment] = [], answering item: String?, connection: BackendConnection
    ) {
        guard Pref.chatEnabled else { return }
        prepareTurnPermissions()
        running = true
        liveTokensPerSecond = nil
        streamRate = ChatStreamRate()
        rateExpiry?.cancel(); rateExpiry = nil
        onChange()
        revision += 1
        let told = aside
        aside = nil
        let style = StyleLibrary.readProject(project)
        let needsHandoff = transcript.cliSession == nil && transcript.history.isEmpty
        let handoff = needsHandoff || kind.acp != nil ? transcript.handoff(excluding: item) : nil
        let setup = BackendSetup(connection: connection, kind: kind, transcript: transcript)
        let turnModel = setup.connection.displayModel(active: (backend as? ACPChatBackend)?.activeModel)
        transcript.beginTurn(item: item, backend: kind, model: turnModel)
        let disconnected = tools?.isClosed == true
        if disconnected { tools = nil }
        let reuse =
            !disconnected && setup.identity == backendConfig && (backend as? ACPChatBackend)?.disconnected != true
            ? backend : nil
        let current = turnContext(answering: item, style: style)
        let context = [
            needsHandoff ? handoff : nil,
            ChatPrompt.studio,
            transcript.plan.flatMap { $0.current == nil ? nil : $0 }.map {
                "Plan: \($0.goal.prefix(240)) · Next: \($0.current?.title.prefix(200) ?? "done")"
            },
            told, current.prompt(after: reuse != nil && !needsHandoff ? sentContext : nil),
            transcript.pendingReview?.context,
            connection.needsModelGuidance ? ChatPrompt.modelGuidance(turnModel, acp: false) : nil,
        ].compactMap { $0 }.joined(separator: "\n")
        installEditorApproval()
        let emit = eventSink()
        let server = tools
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let b: ChatBackend
                if let reuse { b = reuse } else { b = try await self.makeBackend(setup, server: server) }
                try Task.checkCancellation()
                if reuse == nil, !needsHandoff { (b as? ACPChatBackend)?.fallbackHandoff = handoff }
                let review = await MainActor.run { () -> CodexTurn? in
                    self.activatePreparedAudio(for: connection)
                    guard b is CodexChatBackend else { return nil }
                    return CodexTurn(transcript: self.transcript, style: style, model: turnModel)
                }
                try Task.checkCancellation()
                if let review, let codex = b as? CodexChatBackend {
                    try await review.send(text, attachments: attachments, context: context, to: codex, emit: emit)
                } else {
                    try await b.send(text, attachments: attachments, context: context, onEvent: emit)
                }
                self.finish(nil, sent: current)
            } catch {
                self.finish(Task.isCancelled ? CancellationError() : error)
            }
        }
    }

    func stop() {
        guard running else { return }
        stopping = true
        revokeChatAudio()
        liveTokensPerSecond = nil
        endTurnPermissions()
        task?.cancel()
        if !(backend is ACPChatBackend) { backend?.close() }
    }

    private func finish(_ error: Error?, sent current: TurnContext? = nil) {
        DispatchQueue.main.async { [self] in
            drain()
            // An interrupted review can arrive in the final event batch without
            // the author having received the new context.
            sentContext = transcript.pendingReview?.reason == .unavailable ? nil : current
            endTurnPermissions()
            transcript.endThinking()
            if let i = transcript.turns.indices.last, transcript.turns[i].measuredSpeed == nil {
                transcript.turns[i].estimatedSpeed = streamRate.average
            }
            let outcome = Self.outcome(error)
            transcript.endTurn(outcome)
            recordSceneRevisions()
            if error != nil { revokeChatAudio() }
            if let b = backend, error == nil || transcript.cliSession != nil || !transcript.history.isEmpty {
                transcript.history = b.history
                transcript.cliSession = b.cliSession
            }
            if let error {
                recoverFromFailure(error, stopped: outcome == .stopped)
            } else if limitedBackend == transcript.turns.last?.backend {
                limitedBackend = nil
            }
            transcript.closeUnfinishedActions()
            running = false
            stopping = false
            liveTokensPerSecond = nil
            rateExpiry?.cancel(); rateExpiry = nil
            task = nil
            revision += 1
            persist()
            advanceQueue(succeeded: error == nil)
        }
    }

    private func recoverFromFailure(_ error: Error, stopped: Bool) {
        // Review already consumed this answer. Resume the draft instead of reopening the brief.
        if transcript.pendingReview == nil, let id = transcript.turns.last?.item,
            transcript.items.contains(where: { $0.id == id && $0.kind == .choice })
        {
            transcript.clearAnswer(id)
            transcript.plan?.waiting = true
        }
        let message = String(describing: error).lowercased()
        if ["usage limit", "insufficient_quota", "quota exceeded", "credit balance", "429", "rate limit"]
            .contains(where: message.contains)
        {
            limitedBackend = transcript.turns.last?.backend
        }
        resetBackend()
        if stopped {
            transcript.items.append(ChatItem(kind: .notice, text: "Stopped."))
        } else if error is MCPClientError {
            tools = nil
            transcript.items.append(ChatItem(kind: .error, text: "\(error). Send again to restart it."))
        } else {
            transcript.items.append(ChatItem(kind: .error, text: "\(error)"))
        }
    }

    private func advanceQueue(succeeded: Bool) {
        let sendPending = succeeded || flushAfterStop
        let reply = pendingChoiceReply
        pendingChoiceReply = nil
        flushAfterStop = false
        if let reply {
            if sendPending {
                let connection = noteBackendSwitch()
                run(reply.text, answering: reply.choiceID, connection: connection)
            } else {
                transcript.clearAnswer(reply.choiceID)
                revision += 1
                persist()
            }
        } else if sendPending {
            sendNextQueued()
        }
    }

    private static func outcome(_ error: Error?) -> ChatTurn.Outcome {
        switch error {
        case nil: return .done
        case is CancellationError: return .stopped
        case let e as URLError where e.code == .cancelled: return .stopped
        default: return .failed
        }
    }
}

/// Capture the transcript and options together on the main actor. Building a
/// review brief and sending the request can then run without reading live UI state.
private struct CodexTurn {
    let transcript: ChatTranscript
    let style: StyleProfile?
    let model: String
    let independent = ChatSettings.independentReview
    let director = ChatSettings.directorEye

    func send(
        _ text: String, attachments: [ChatAttachment], context: String,
        to codex: CodexChatBackend, emit: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        if UserDefaults.standard.bool(forKey: "chat.codexEarlyCompaction") {
            codex.earlyCompactionWindow =
                transcript.turns.last {
                    $0.backend == .codex && $0.model == model && $0.codexCompacted != nil
                }?.contextWindow
        } else {
            codex.earlyCompactionWindow = nil
        }
        let request =
            transcript.firstCut == true && director
            ? DirectorRequest(transcript: transcript, style: style) : nil
        try await codex.send(
            text, attachments: attachments, context: context,
            reviewBrief: independent ? transcript.visualBrief(in: style) : nil,
            priorReview: independent ? transcript.pendingReview : nil,
            heldRevisions: independent ? transcript.heldReviewRevisions : nil,
            directorReview: request, onEvent: emit)
    }
}
