import ArclightCore
import Foundation

@Observable final class ChatController: @unchecked Sendable {
    var transcript: ChatTranscript
    var running = false
    var draft = ""
    struct Annotation: Identifiable, Equatable {
        let id = UUID()
        let reference: String
        var note = ""
        var isExcerpt = false
        var soundRequest: SoundRequestSummary?
    }
    var annotations: [Annotation] = []
    func annotate(_ reference: String) {
        annotations.append(Annotation(reference: reference))
    }
    var composedText: String {
        let notes = annotations.map { $0.reference + ($0.note.isEmpty ? "" : " — " + $0.note) }
        return (notes + [draft]).joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private(set) var pending: [ChatAttachment] = []
    var revision = 0
    var limits: ChatLimits?
    var limitedBackend: ChatBackendKind?
    var liveTokensPerSecond: Double?
    @ObservationIgnored var streamRate = ChatStreamRate()
    @ObservationIgnored var rateExpiry: DispatchWorkItem?

    let project: URL
    @ObservationIgnored var note: () -> ChatEditorNote? = { nil }
    @ObservationIgnored var checkpoint: () -> [String: Int]? = { nil }
    @ObservationIgnored var revert: ([String: Int], [String: Int]) -> ChatRestoreResult = { _, _ in .unavailable }
    @ObservationIgnored var frame: () -> URL? = { nil }

    func attachFrame() {
        guard let u = frame() else { say("Couldn't render the current frame."); return }
        attach(files: [u])
        try? FileManager.default.removeItem(at: u)
    }

    @ObservationIgnored var aside: String?

    @ObservationIgnored var tools: MCPStdioClient?
    @ObservationIgnored var backend: ChatBackend?
    @ObservationIgnored var backendConfig: BackendIdentity?
    @ObservationIgnored var editorApproval: EditorApproval?
    struct ImageScope: Equatable {
        let chat: String
        let session: String
    }
    // Volatile consent for one request. Never read permissions from a transcript or project.
    struct FirstCutPermissions {
        var generatedImages = false
        var audioReview = false
    }
    var firstCutPermissions = FirstCutPermissions()
    @ObservationIgnored var allowedImages: ImageScope?
    var audioChatGrant: UUID?
    var preparedAudio: BackendConnection?

    func revokeChatAudio() {
        firstCutPermissions.audioReview = false
        allowedListening = nil
        audioChatGrant = nil
        preparedAudio = nil
    }

    func activatePreparedAudio(for connection: BackendConnection) {
        defer { preparedAudio = nil }
        guard !stopping, kind == .codex, preparedAudio == connection, connection == .current(.codex),
            let codex = backend as? CodexChatBackend
        else { return }
        firstCutPermissions.audioReview = false
        audioChatGrant = codex.audioAuthor
    }
    var allowedListening: (scope: ChatApproval.ListeningScope, remaining: Int)?
    @ObservationIgnored var approvalReply:
        (id: String, reply: EditorApproval.Reply, images: ImageScope?, listening: ChatApproval.ListeningScope?)?
    @ObservationIgnored var sentContext: TurnContext?
    @ObservationIgnored var lastKind: ChatBackendKind?
    @ObservationIgnored var task: Task<Void, Never>?
    let inbox = EventInbox()

    @ObservationIgnored var onChange: () -> Void = {}

    var id: String { transcript.id }

    init(project: URL, transcript t: ChatTranscript = ChatTranscript()) {
        self.project = project
        transcript = t
        if t.firstCut == nil, t.items.isEmpty, t.turns.isEmpty, t.cliSession == nil {
            transcript.firstCut = !ChatSettings.hasExplicitDirection || ChatSettings.directionStages.isEmpty
        }
        lastKind = t.turns.last(where: { $0.backend != nil })?.backend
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

    @MainActor func loadCodexMetrics() async {
        guard let turn = transcript.turns.last, turn.backend == .codex, turn.outcome == .done,
            turn.codexCompacted == nil, let session = transcript.cliSession
        else { return }
        let url = project
        let metrics = await Task.detached(priority: .utility) {
            CodexTurnMetrics.read(session: session, project: url, turn: turn)
        }.value
        guard !Task.isCancelled, let metrics, transcript.cliSession == session,
            let i = transcript.turns.indices.last, transcript.turns[i].id == turn.id
        else { return }
        var updated = transcript.turns[i]
        if let context = metrics.context, let window = metrics.window {
            updated.context = context
            updated.contextWindow = window
            updated.requests = metrics.requests
            updated.reasoningTokens = metrics.reasoning
        }
        updated.codexCustomCalls = metrics.customCalls
        updated.codexCompacted = metrics.compacted
        transcript.turns[i] = updated
        revision += 1
    }

    func settingsChanged() {
        if preparedAudio != .current(ChatSettings.backend) { preparedAudio = nil }
        if kind != ChatSettings.backend {
            firstCutPermissions = FirstCutPermissions()
            audioChatGrant = nil
        }
        kind = ChatSettings.backend
        switch kind {
        case .openAI, .openRouter, .ollama, .lmStudio, .llamaCpp, .compatible:
            hasCredentials = ChatSettings.endpoint(kind)?.ready == true
        case .api: hasCredentials = KeychainStore.chatKey() != nil
        case .gateway: hasCredentials = KeychainStore.vercelGatewayKey() != nil
        case .cli, .hermes, .codex, .antigravity, .opencode, .gemini: hasCredentials = true
        }
    }

    var canSend: Bool {
        Pref.chatEnabled && hasCredentials && (!composedText.isEmpty || !pending.isEmpty)
    }

    struct Queued: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var files: [ChatAttachment]
    }

    var queue: [Queued] = []
    var stopping = false
    // When a choice is pending, the composer sends a separate message by default; the user
    // opts in to answering the choice so a status question can't silently resolve it.
    var replyingToChoice = false
    let frameNotes = ChoiceFrameNotes()
    @ObservationIgnored var flushAfterStop = false
    @ObservationIgnored var pendingChoiceReply: (choiceID: String, text: String)?
    @ObservationIgnored var lastSave = Date.distantPast

    var pendingItemID: String? { transcript.pendingChoice?.id ?? transcript.pendingApproval?.id }

    func send() {
        let text = composedText
        guard canSend else { return }
        let files = pending
        draft = ""
        annotations = []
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

    func sendNextQueued() {
        guard Pref.chatEnabled, !running, !queue.isEmpty else { return }
        let all = queue
        queue = []
        post(all.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n"), files: all.flatMap(\.files))
    }

    func post(_ text: String, files: [ChatAttachment]) {
        let connection = noteBackendSwitch()
        let waiting = transcript.pendingChoice
        let explicitReply = replyingToChoice
        replyingToChoice = false
        transcript.plan?.waiting = false
        if transcript.plan?.isComplete == true { transcript.plan = nil }
        var mine = ChatItem(kind: .user, text: text, attachments: files.isEmpty ? nil : files)
        if waiting != nil && !explicitReply { mine.preservesChoice = true }
        mine.checkpoint = checkpoint()
        mine.historyCount = transcript.history.count
        transcript.items.append(mine)
        persist()
        if let c = waiting, explicitReply {
            let a = ChatChoice.Answer(comment: text, typed: true, frameNotes: frameNotes.notes(for: c))
            transcript.answer(c.id, a)
            persist()
            run(c.resultText(a), attachments: files, answering: mine.id, connection: connection)
        } else {
            run(text, attachments: files, answering: mine.id, connection: connection)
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

    func canGoBack(_ item: ChatItem) -> Bool { !running && item.kind == .user && item.checkpoint != nil }

    func rename(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript.name = n.isEmpty ? nil : n
        persist()
    }

    enum Status { case idle, running, waiting, failed }

    // A backend can still be closing its turn after it has delivered a choice.
    // A separate follow-up message may also run while an older choice stays available.
    var waitingForChoice: Bool {
        guard let choice = transcript.pendingChoice else { return false }
        return !running || transcript.items.last(where: { $0.kind == .user || $0.kind == .choice })?.id == choice.id
    }

    var status: Status {
        if waitingForChoice { return .waiting }
        if running { return .running }
        if transcript.pendingChoice != nil || transcript.pendingApproval != nil { return .waiting }
        return transcript.items.last?.kind == .error ? .failed : .idle
    }

    var activity: String? {
        guard running, !waitingForChoice else { return nil }
        if transcript.pendingApproval != nil { return "Waiting for your approval" }
        if let t = transcript.items.last(where: { $0.kind == .tool && $0.ok == nil }) {
            return ChatToolNames.action(t, live: true)
        }
        switch transcript.items.last?.kind {
        case .thinking?: return "Thinking"
        case .assistant?: return "Writing"
        default: return "Working"
        }
    }

    var persistence = ChatPersistence()
    @ObservationIgnored var deleted = false
}
