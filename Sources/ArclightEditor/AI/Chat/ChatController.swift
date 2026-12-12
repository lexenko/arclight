import ArclightCore
import Foundation

@Observable final class ChatController: @unchecked Sendable {
    private(set) var transcript: ChatTranscript
    private(set) var running = false
    var draft = ""
    private(set) var pending: [ChatAttachment] = []
    private(set) var revision = 0
    private(set) var limits: ChatLimits?
    private(set) var liveTokensPerSecond: Double?
    @ObservationIgnored private var streamChars = 0
    @ObservationIgnored private var streamActiveTime: Double = 0
    @ObservationIgnored private var streamLastTick: Date?

    let project: URL
    @ObservationIgnored var note: () -> String? = { nil }
    @ObservationIgnored var checkpoint: () -> [String: Int] = { [:] }
    @ObservationIgnored var revert: ([String: Int]) -> [String] = { _ in [] }
    @ObservationIgnored var frame: () -> URL? = { nil }

    func attachFrame() {
        guard let u = frame() else { say("Couldn't render the current frame."); return }
        attach(files: [u])
        try? FileManager.default.removeItem(at: u)
    }

    @ObservationIgnored private var aside: String?

    @ObservationIgnored private var tools: MCPStdioClient?
    @ObservationIgnored private var backend: ChatBackend?
    @ObservationIgnored private var backendConfig = ""
    @ObservationIgnored private var lastKind: ChatBackendKind?
    @ObservationIgnored private var task: Task<Void, Never>?
    private let inbox = EventInbox()

    @ObservationIgnored var onChange: () -> Void = {}

    var id: String { transcript.id }

    init(project: URL, transcript t: ChatTranscript = ChatTranscript()) {
        self.project = project
        transcript = t
        for i in transcript.items.indices
        where (transcript.items[i].kind == .tool || transcript.items[i].kind == .approval)
            && transcript.items[i].ok == nil
        {
            transcript.items[i].ok = false
        }
        transcript.closeAbandonedTurn()
        settingsChanged()
    }

    deinit {
        task?.cancel()
        backend?.close()
        tools?.close()
    }

    private(set) var kind = ChatSettings.backend
    private(set) var hasCredentials = false

    func settingsChanged() {
        kind = ChatSettings.backend
        hasCredentials = kind != .api || KeychainStore.chatKey() != nil
    }

    var statusLine: String {
        switch kind {
        case .api: return ChatSettings.model.label
        case .cli: return "\(ChatSettings.model.label) · your command-line agent"
        case .hermes:
            let configured = ChatSettings.hermesModel
            if let m = (backend as? HermesChatBackend)?.activeModel ?? (configured.isEmpty ? nil : configured) {
                return "\(HermesModelOption.shortId(m)) · Hermes"
            }
            return "Hermes Agent"
        }
    }

    var canSend: Bool {
        hasCredentials && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pending.isEmpty)
    }

    struct Queued: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var files: [ChatAttachment]
    }

    private(set) var queue: [Queued] = []
    private(set) var stopping = false
    @ObservationIgnored private var flushAfterStop = false

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        let files = pending
        draft = ""
        pending = []
        if running {
            queue.append(Queued(text: text, files: files))
            return
        }
        post(text, files: files)
    }

    func edit(queued q: Queued) {
        guard let i = queue.firstIndex(of: q) else { return }
        queue.remove(at: i)
        insert(q.text, files: q.files)
    }

    func insert(_ text: String, files: [ChatAttachment] = []) {
        draft = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : draft + "\n\n" + text
        pending = Array((pending + files).prefix(Self.maxAttachments))
    }

    func remove(queued q: Queued) { queue.removeAll { $0.id == q.id } }

    func sendQueuedNow() {
        guard running, !queue.isEmpty else { return }
        flushAfterStop = true
        stop()
    }

    private func sendNextQueued() {
        guard !running, !queue.isEmpty else { return }
        let all = queue
        queue = []
        post(all.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n"), files: all.flatMap(\.files))
    }

    private func post(_ text: String, files: [ChatAttachment]) {
        noteBackendSwitch()
        let waiting = transcript.pendingChoice
        transcript.plan?.waiting = false
        if transcript.plan?.isComplete == true { transcript.plan = nil }
        var mine = ChatItem(kind: .user, text: text, attachments: files.isEmpty ? nil : files)
        mine.checkpoint = checkpoint()
        mine.historyCount = transcript.history.count
        transcript.items.append(mine)
        persist()
        if let c = waiting {
            let a = ChatChoice.Answer(comment: text, typed: true)
            transcript.answer(c.id, a)
            run(c.resultText(a), attachments: files, answering: mine.id)
        } else {
            run(text, attachments: files, answering: mine.id)
        }
    }

    static let maxAttachments = 10

    func attach(files urls: [URL]) {
        for u in urls { add { try ChatAttachment.store(file: u, project: project) } }
    }

    func attach(image png: Data, name: String = "Pasted image.png") {
        add { try ChatAttachment.store(data: png, name: name, project: project) }
    }

    func remove(_ a: ChatAttachment) {
        pending.removeAll { $0.id == a.id }
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: a.path).deletingLastPathComponent())
    }

    private func add(_ make: () throws -> ChatAttachment) {
        guard pending.count < Self.maxAttachments else {
            say("At most \(Self.maxAttachments) files per message.")
            return
        }
        do { pending.append(try make()) } catch { say("\(error)") }
    }

    private(set) var composerNote: String?

    private func say(_ s: String) {
        composerNote = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.composerNote == s { self?.composerNote = nil }
        }
    }

    func resolve(_ approval: ChatApproval, option: ChatApproval.Option?) {
        guard running, transcript.pendingApproval?.id == approval.id else { return }
        transcript.resolveApproval(approval.id, option: option)
        backend?.resolveApproval(approval.id, option: option?.id)
        revision += 1
        persist()
    }

    func answer(_ choice: ChatChoice, picked: [String], comment: String) {
        guard !running, transcript.pendingChoice?.id == choice.id else { return }
        noteBackendSwitch()
        let a = ChatChoice.Answer(picked: picked, comment: comment)
        transcript.answer(choice.id, a)
        transcript.plan?.waiting = false
        persist()
        run(choice.resultText(a), answering: choice.id)
    }

    private func noteBackendSwitch() {
        if let lastKind, lastKind != kind {
            if (lastKind == .cli && kind == .hermes) || (lastKind == .hermes && kind == .cli) {
                transcript.cliSession = nil
            }
            if !transcript.items.isEmpty {
                transcript.items.append(
                    ChatItem(kind: .notice, text: "Switched how the chat runs: the AI doesn't see the messages above."))
            }
        }
        lastKind = kind
    }

    private func run(_ text: String, attachments: [ChatAttachment] = [], answering item: String?) {
        running = true
        liveTokensPerSecond = nil
        streamChars = 0
        streamActiveTime = 0
        streamLastTick = Date()
        onChange()
        revision += 1
        let told = aside
        aside = nil
        let context = [
            told, note(), ChatPrompt.projectNote(ProjectNotes.read(project)),
            ChatPrompt.directionNote(ChatSettings.directionStages),
            ChatPrompt.soundNote(SoundNotes.read(project)),
        ].compactMap { $0 }
            .joined(separator: "\n")
        let setup = Setup(
            kind: kind, model: ChatSettings.model, effort: ChatSettings.effort, cliPath: ChatSettings.cliPath,
            hermesPath: ChatSettings.hermesPath, hermesModel: ChatSettings.hermesModel,
            key: kind == .api ? KeychainStore.chatKey() : nil, history: transcript.history,
            session: transcript.cliSession, web: ChatSettings.webSearch)
        let turnModel: String = {
            if setup.kind == .hermes {
                if !setup.hermesModel.isEmpty { return setup.hermesModel }
                return (backend as? HermesChatBackend)?.activeModel ?? "hermes"
            }
            return setup.model.rawValue
        }()
        transcript.beginTurn(item: item, backend: setup.kind, model: turnModel)
        let reuse = setup.config == backendConfig ? backend : nil
        let server = tools
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let b: ChatBackend
                if let reuse { b = reuse } else { b = try await self.make(setup, server: server) }
                let inbox = self.inbox
                try await b.send(text, attachments: attachments, context: context) { [weak self] e in
                    if inbox.post(e) { DispatchQueue.main.asyncAfter(deadline: .now() + 1 / 30) { self?.drain() } }
                }
                self.finish(nil)
            } catch {
                self.finish(error)
            }
        }
    }

    func stop() {
        guard running else { return }
        stopping = true
        task?.cancel()
        backend?.close()
    }

    func canGoBack(_ item: ChatItem) -> Bool { !running && item.kind == .user && item.checkpoint != nil }

    func revertTurn(_ item: ChatItem) {
        guard canGoBack(item), let c = item.checkpoint else { return }
        let scenes = revert(c)
        let what =
            scenes.isEmpty ? "Nothing had changed since this message." : "Put back: \(scenes.joined(separator: ", "))."
        transcript.items.append(ChatItem(kind: .notice, text: "Reverted this turn. \(what)"))
        if !scenes.isEmpty {
            aside =
                "[The user reverted the changes made after their message “\(item.text.prefix(120))”. "
                + "Scenes put back to how they were before it: \(scenes.joined(separator: ", ")). Read a scene again before editing it.]"
        }
        revision += 1
        persist()
    }

    private func rewindTo(_ item: ChatItem) -> [ChatAttachment]? {
        guard canGoBack(item), let c = item.checkpoint, let i = transcript.items.firstIndex(where: { $0.id == item.id })
        else { return nil }
        let scenes = revert(c)
        let files = item.attachments ?? []
        transcript.items.removeSubrange(i...)
        transcript.plan = nil
        queue = []
        if let n = item.historyCount, n <= transcript.history.count {
            transcript.history = Array(transcript.history.prefix(n))
        }
        if transcript.cliSession != nil {
            aside =
                "[The user went back to an earlier message and rewrote it. Everything you did after that point was "
                + "undone (scenes put back: \(scenes.isEmpty ? "none" : scenes.joined(separator: ", "))). "
                + "Disregard your work after it and read scenes again before editing.]"
        }
        backend?.close()
        backend = nil
        backendConfig = ""
        return files
    }

    func editFrom(_ item: ChatItem) {
        guard let files = rewindTo(item) else { return }
        insert(item.text, files: files)
        revision += 1
        persist()
    }

    func commitInlineEdit(_ item: ChatItem, newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingFiles = item.attachments ?? []
        guard !trimmed.isEmpty || !existingFiles.isEmpty else { return }
        guard let files = rewindTo(item) else { return }
        revision += 1
        post(trimmed, files: files)
    }

    func rename(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript.name = n.isEmpty ? nil : n
        persist()
    }

    enum Status { case idle, running, waiting, failed }

    var status: Status {
        if running { return .running }
        if transcript.pendingChoice != nil || transcript.pendingApproval != nil { return .waiting }
        return transcript.items.last?.kind == .error ? .failed : .idle
    }

    var activity: String? {
        guard running else { return nil }
        if transcript.pendingApproval != nil { return "Waiting for your approval" }
        if let t = transcript.items.last(where: { $0.kind == .tool && $0.ok == nil }) {
            return ChatToolNames.doing(t.tool ?? "")
        }
        switch transcript.items.last?.kind {
        case .thinking?: return "Thinking"
        case .assistant?: return "Writing"
        default: return "Working"
        }
    }

    private func drain() {
        let events = inbox.take()
        guard !events.isEmpty else { return }
        let now = Date()
        var t = transcript
        var l = limits
        let hadOpenToolBefore = t.items.contains { $0.kind == .tool && $0.ok == nil }
        var addedChars = 0
        for e in events {
            if case .limits(let report) = e {
                l = report.merged(onto: l)
            } else {
                switch e {
                case .text(let s), .thinking(let s): addedChars += s.count
                default: break
                }
                t.apply(e, now: now)
            }
        }
        let hasOpenToolAfter = t.items.contains { $0.kind == .tool && $0.ok == nil }
        if let last = streamLastTick, !hadOpenToolBefore {
            streamActiveTime += max(0, now.timeIntervalSince(last))
        }
        streamLastTick = hasOpenToolAfter ? nil : now
        streamChars += addedChars
        if streamActiveTime >= 0.8 && streamChars >= 32 {
            liveTokensPerSecond = (Double(streamChars) / 4.0) / streamActiveTime
        }
        transcript = t
        if l != limits { limits = l }
        revision += 1
        if Date().timeIntervalSince(lastSave) > 4 {
            lastSave = Date()
            persist()
        }
    }

    @ObservationIgnored private var lastSave = Date.distantPast

    func replay(_ events: [ChatEvent]) {
        if !running { running = true }
        for e in events { _ = inbox.post(e) }
        drain()
    }

    private func persist() {
        transcript.updated = Date()
        let t = transcript, p = project
        Self.saver.async { t.save(project: p) }
        onChange()
    }

    static let saver = DispatchQueue(label: "arclight.chat.save", qos: .utility)

    private func finish(_ error: Error?) {
        DispatchQueue.main.async { [self] in
            drain()
            transcript.endThinking()
            transcript.endTurn(Self.outcome(error))
            if let b = backend {
                transcript.history = b.history
                transcript.cliSession = b.cliSession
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
            streamLastTick = nil
            task = nil
            revision += 1
            persist()
            let flush = flushAfterStop
            flushAfterStop = false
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

    private struct Setup {
        var kind: ChatBackendKind
        var model: ChatModel
        var effort: ChatEffort
        var cliPath: String
        var hermesPath: String
        var hermesModel: String
        var key: String?
        var history: [JSONValue]
        var session: String?
        var web: Bool
        var config: String {
            "\(kind)|\(model)|\(effort)|\(cliPath)|\(hermesPath)|\(hermesModel)|\(key?.hashValue ?? 0)|\(web)"
        }
    }

    private func make(_ setup: Setup, server: MCPStdioClient?) async throws -> ChatBackend {
        let path = project.path
        let made: ChatBackend
        switch setup.kind {
        case .api:
            guard let key = setup.key else { throw ChatAPIError.noKey }
            let runner: MCPStdioClient
            if let server { runner = server } else { runner = try await toolServer() }
            await MainActor.run { tools = runner }
            made = APIChatBackend(
                client: MessagesAPIClient(key: key), runner: runner, model: setup.model, effort: setup.effort,
                projectPath: path, history: setup.history, web: setup.web)
        case .cli:
            guard let exe = CLILocator.locate(custom: setup.cliPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Claude CLI (`claude`). Set its path in Settings ▸ AI.")
            }
            made = CLIChatBackend(
                executable: exe, model: setup.model, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session)
        case .hermes:
            guard let exe = CLILocator.locateHermes(custom: setup.hermesPath) else {
                throw ChatAPIError.stream(
                    "couldn't find Hermes Agent (`hermes`). Set its path in Settings ▸ AI ▸ Chat.")
            }
            made = HermesChatBackend(
                executable: exe, model: setup.hermesModel, effort: setup.effort, projectPath: path,
                serverCommand: MCPSetup.executable,
                session: setup.session)
        }
        await MainActor.run {
            backend?.close()
            backend = made
            backendConfig = setup.config
        }
        return made
    }

    private func toolServer() async throws -> MCPStdioClient {
        let c = MCPStdioClient(
            transport: ProcessTransport(
                executable: URL(fileURLWithPath: MCPSetup.executable), arguments: ["mcp", "--project", project.path]))
        try await c.connect(clientName: "arclight-chat", version: ArclightVersion.display)
        return c
    }
}

private final class EventInbox: @unchecked Sendable {
    private var events: [ChatEvent] = []
    private let lock = NSLock()

    func post(_ e: ChatEvent) -> Bool {
        lock.withLock {
            events.append(e)
            return events.count == 1
        }
    }

    func take() -> [ChatEvent] {
        lock.withLock {
            defer { events = [] }
            return events
        }
    }
}
