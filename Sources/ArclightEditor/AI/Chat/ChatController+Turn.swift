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

    static func creativeDirection(
        editor: ChatEditorNote?, style: StyleProfile?, transcript: ChatTranscript, stages: [ChatChoice.Stage]
    ) -> String? {
        stages.contains(.look)
            ? editor?.creativeDirection(style, transcript: transcript, exploreLooks: true)
            : nil
    }

    static let allowImages = ChatApproval.Option(
        id: "allow_chat_images", name: "Allow images for this chat", kind: "allow_session")

    static let listeningLimit = 10
    static let allowListening = ChatApproval.Option(
        id: "allow_scene_listening", name: "Allow for this reply", kind: "allow_turn")

    static let allowChatAudio = ChatApproval.Option(
        id: "allow_chat_audio", name: "Allow audio for this chat", kind: "allow_session")

    private func verifiedAuthor(_ scope: ChatApproval.ListeningScope) -> UUID? {
        guard kind == .codex, let author = scope.author,
            author == (backend as? CodexChatBackend)?.audioAuthor
        else { return nil }
        return author
    }

    private var imageSession: String? {
        (backend as? CodexChatBackend)?.runningAuthorSession ?? transcript.cliSession
    }

    func presentEditorApproval(_ request: ChatApproval, reply: @escaping EditorApproval.Reply) {
        guard running, !stopping, transcript.pendingApproval == nil, approvalReply == nil else {
            reply(false)
            return
        }
        var card = request
        card.imageSession = nil
        card.listeningScope = nil
        var scope: ImageScope?
        if kind == .codex, let session = request.imageSession, session == imageSession {
            scope = ImageScope(chat: id, session: session)
            if allowedImages == scope || firstCutPermissions.generatedImages {
                reply(true)
                return
            }
            card.options.append(Self.allowImages)
        } else if let listening = request.listeningScope {
            if let author = verifiedAuthor(listening) {
                if audioChatGrant == author {
                    reply(true)
                    return
                }
                card.options.append(Self.allowChatAudio)
            }
            if kind == .codex, firstCutPermissions.audioReview {
                firstCutPermissions.audioReview = false
                allowedListening = (listening, Self.listeningLimit - 1)
                reply(true)
                return
            }
            if let grant = allowedListening, grant.scope == listening, grant.remaining > 0 {
                allowedListening = (listening, grant.remaining - 1)
                reply(true)
                return
            }
            card.options.append(Self.allowListening)
        }
        approvalReply = (card.id, reply, scope, request.listeningScope)
        replay([.approval(card)])
    }

    func resolve(_ approval: ChatApproval, option: ChatApproval.Option?) {
        guard running, transcript.pendingApproval?.id == approval.id else { return }
        transcript.resolveApproval(approval.id, option: option)
        if let pending = approvalReply, pending.id == approval.id {
            approvalReply = nil
            if option == Self.allowImages, let scope = pending.images, scope.chat == id,
                scope.session == imageSession, kind == .codex
            {
                allowedImages = scope
                pending.reply(true)
            } else if option == Self.allowChatAudio, let scope = pending.listening,
                let author = verifiedAuthor(scope), !stopping
            {
                allowedListening = nil
                audioChatGrant = author
                pending.reply(true)
            } else if option == Self.allowListening, let scope = pending.listening, !stopping {
                allowedListening = (scope, Self.listeningLimit - 1)
                pending.reply(true)
            } else {
                pending.reply(option?.id == "allow")
            }
        } else {
            backend?.resolveApproval(approval.id, option: option?.id)
        }
        revision += 1
        persist()
    }

    func answer(_ choice: ChatChoice, picked: [String], comment: String) {
        guard transcript.pendingChoice?.id == choice.id else { return }
        let notes = frameNotes.notes(for: choice)
        // The card preselects a sole option. Sending frame comments isn't approval of that board.
        let selection = choice.options.count == 1 && !notes.isEmpty ? [] : picked
        let a = ChatChoice.Answer(picked: selection, comment: comment, frameNotes: notes)
        if running {
            transcript.answer(choice.id, a)
            transcript.plan?.waiting = false
            pendingChoiceReply = (choice.id, choice.resultText(a))
            revision += 1
            persist()
            return
        }
        let connection = noteBackendSwitch()
        transcript.answer(choice.id, a)
        transcript.plan?.waiting = false
        persist()
        run(choice.resultText(a), answering: choice.id, connection: connection)
    }

    @discardableResult
    func noteBackendSwitch() -> BackendConnection {
        let connection = BackendConnection.current(kind)
        let destination = connection.historyDestination
        let changed = !transcript.history.isEmpty && transcript.historyDestination != destination
        transcript.historyDestination = destination
        if changed || (lastKind != nil && lastKind != kind) {
            allowedImages = nil
            transcript.cliSession = nil
            transcript.history = []
            limits = nil
            resetBackend()
            if !transcript.items.isEmpty {
                transcript.items.append(
                    ChatItem(kind: .notice, text: "Switched to \(kind.title). Sharing a summary of this chat."))
            }
        }
        lastKind = kind
        return connection
    }

    func run(
        _ text: String, attachments: [ChatAttachment] = [], answering item: String?, connection: BackendConnection
    ) {
        guard Pref.chatEnabled else { return }
        if !firstCut || kind != .codex || !transcript.turns.isEmpty || transcript.cliSession != nil {
            firstCutPermissions = FirstCutPermissions()
        }
        allowedListening = nil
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
        let editor = note()
        if let item, let state = editor?.audioState,
            let index = transcript.items.lastIndex(where: { $0.id == item && $0.kind == .user }),
            transcript.items[index].audioFeedback == nil,
            let feedback = BriefPromise.resolveNegation(
                transcript.items[index].text, against: state,
                isInitialBrief: !transcript.items[..<index].contains { $0.kind == .user })
        {
            transcript.items[index].audioFeedback = feedback
            persist()
        }
        let established = editor?.hasEstablishedLook(style) == true
        let configured = ChatSettings.directionStages
        let stages =
            firstCut
            ? [] : (transcript.firstCut == false && configured.isEmpty ? ChatChoice.Stage.direction : configured)
        let direction =
            established && transcript.firstCut == nil && !ChatSettings.hasExplicitDirection
            ? "<direction>Continue the established style. Ask once at storyboard for a new batch, unless the user requests direct work or a new look.</direction>"
            : ChatPrompt.directionNote(stages)
        let current = TurnContext(
            editorNote: editor?.text, projectNotes: ChatPrompt.projectNote(ProjectNotes.read(project)),
            style: ChatPrompt.styleNote(style, project: project),
            sound: ChatPrompt.soundNote(SoundNotes.read(project)), direction: direction,
            creativeDirection: Self.creativeDirection(
                editor: editor, style: style, transcript: transcript, stages: stages))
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
        editorApproval = EditorApproval(project: project) { [weak self] card, reply in
            DispatchQueue.main.async {
                guard let self else { reply(false); return }
                self.presentEditorApproval(card, reply: reply)
            }
        }
        let server = tools
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let b: ChatBackend
                if let reuse { b = reuse } else { b = try await self.makeBackend(setup, server: server) }
                try Task.checkCancellation()
                if reuse == nil, !needsHandoff { (b as? ACPChatBackend)?.fallbackHandoff = handoff }
                let inbox = self.inbox
                let emit: @Sendable (ChatEvent) -> Void = { [weak self] e in
                    if inbox.post(e) { DispatchQueue.main.asyncAfter(deadline: .now() + 1 / 30) { self?.drain() } }
                }
                await MainActor.run { self.activatePreparedAudio(for: connection) }
                if let codex = b as? CodexChatBackend {
                    let window = transcript.turns.last {
                        $0.backend == .codex && $0.model == turnModel && $0.codexCompacted != nil
                    }?.contextWindow
                    codex.earlyCompactionWindow =
                        UserDefaults.standard.bool(forKey: "chat.codexEarlyCompaction") ? window : nil
                }
                let directorRequest: DirectorRequest? =
                    firstCut && ChatSettings.directorEye
                    ? DirectorRequest(transcript: transcript, style: style)
                    : nil
                if let codex = b as? CodexChatBackend, ChatSettings.independentReview || directorRequest != nil {
                    try await codex.send(
                        text, attachments: attachments, context: context,
                        reviewBrief: ChatSettings.independentReview ? transcript.visualBrief(in: style) : nil,
                        priorReview: ChatSettings.independentReview ? transcript.pendingReview : nil,
                        heldRevisions: ChatSettings.independentReview ? transcript.heldReviewRevisions : nil,
                        directorReview: directorRequest, onEvent: emit)
                } else {
                    try await b.send(text, attachments: attachments, context: context, onEvent: emit)
                }
                // A review-only retry can leave the author session untouched.
                self.sentContext = transcript.pendingReview?.reason == .unavailable ? nil : current
                self.finish(nil)
            } catch {
                self.finish(Task.isCancelled ? CancellationError() : error)
            }
        }
    }

    func stop() {
        guard running else { return }
        stopping = true
        revokeChatAudio()
        firstCutPermissions = FirstCutPermissions()
        allowedListening = nil
        liveTokensPerSecond = nil
        approvalReply?.reply(false)
        approvalReply = nil
        editorApproval = nil
        task?.cancel()
        if !(backend is ACPChatBackend) { backend?.close() }
    }

    private func drain() {
        let events = inbox.take()
        guard !events.isEmpty else { return }
        let now = Date()
        var t = transcript
        var l = limits
        for (event, timestamp) in events {
            streamRate.record(event, at: timestamp)
            if case .limits(let report) = event {
                l = report.merged(onto: l)
            } else {
                t.apply(event, now: now)
            }
        }
        transcript = t
        refreshStreamRate()
        if l != limits { limits = l }
        revision += 1
        if Date().timeIntervalSince(lastSave) > 4 {
            lastSave = Date()
            persist()
        }
    }

    private func refreshStreamRate() {
        let now = ProcessInfo.processInfo.systemUptime
        let waiting = waitingForChoice || transcript.pendingApproval != nil
        liveTokensPerSecond = waiting || stopping ? nil : streamRate.live(at: now)
        guard liveTokensPerSecond != nil, let expires = streamRate.expires, rateExpiry == nil else { return }
        // Recheck at expiry even if the provider never sends another event.
        let task = DispatchWorkItem { [weak self] in
            self?.rateExpiry = nil
            self?.refreshStreamRate()
        }
        rateExpiry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, expires - now), execute: task)
    }

    func replay(_ events: [ChatEvent]) {
        if !running { running = true }
        for e in events { _ = inbox.post(e) }
        drain()
    }

    private func finish(_ error: Error?) {
        DispatchQueue.main.async { [self] in
            drain()
            approvalReply?.reply(false)
            approvalReply = nil
            editorApproval = nil
            firstCutPermissions = FirstCutPermissions()
            allowedListening = nil
            transcript.endThinking()
            if let i = transcript.turns.indices.last, transcript.turns[i].measuredSpeed == nil {
                transcript.turns[i].estimatedSpeed = streamRate.average
            }
            transcript.endTurn(Self.outcome(error))
            recordSceneRevisions()
            if error != nil { sentContext = nil; revokeChatAudio() }
            if let b = backend, error == nil || transcript.cliSession != nil || !transcript.history.isEmpty {
                transcript.history = b.history
                transcript.cliSession = b.cliSession
            }
            if let error {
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
            } else if limitedBackend == transcript.turns.last?.backend {
                limitedBackend = nil
            }
            switch error {
            case nil: break
            case is CancellationError: transcript.items.append(ChatItem(kind: .notice, text: "Stopped."))
            case let e as URLError where e.code == .cancelled:
                transcript.items.append(ChatItem(kind: .notice, text: "Stopped."))
            case let e as MCPClientError:
                tools = nil
                backend = nil
                transcript.items.append(ChatItem(kind: .error, text: "\(e). Send again to restart it."))
            case let e?:
                transcript.items.append(ChatItem(kind: .error, text: "\(e)"))
            }
            for i in transcript.items.indices
            where (transcript.items[i].kind == .tool || transcript.items[i].kind == .approval)
                && transcript.items[i].ok == nil
            {
                transcript.items[i].ok = false
            }
            running = false
            stopping = false
            liveTokensPerSecond = nil
            rateExpiry?.cancel(); rateExpiry = nil
            task = nil
            revision += 1
            persist()
            let reply = pendingChoiceReply
            pendingChoiceReply = nil
            let flush = flushAfterStop
            flushAfterStop = false
            if let reply {
                if error == nil || flush {
                    let connection = noteBackendSwitch()
                    run(reply.text, answering: reply.choiceID, connection: connection)
                    return
                } else {
                    transcript.clearAnswer(reply.choiceID)
                    revision += 1
                    persist()
                }
            }
            if error == nil || flush { sendNextQueued() }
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

final class EventInbox: @unchecked Sendable {
    private var events: [(ChatEvent, TimeInterval)] = []
    private let lock = NSLock()

    func post(_ e: ChatEvent) -> Bool {
        lock.withLock {
            events.append((e, ProcessInfo.processInfo.systemUptime))
            return events.count == 1
        }
    }

    func take() -> [(ChatEvent, TimeInterval)] {
        lock.withLock {
            defer { events = [] }
            return events
        }
    }
}
