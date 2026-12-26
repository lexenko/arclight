import ArclightPrompts
import Foundation
import os

public final class CodexChatBackend: ChatBackend, @unchecked Sendable {
    public var history: [JSONValue] { [] }
    public private(set) var cliSession: String?

    let executable: URL
    let model: String
    let effort: ChatEffort
    let projectPath: String
    let serverCommand: String
    /// Set before a serialized chat turn. Leave all other Codex clients and reviews alone.
    public var earlyCompactionWindow: Int?
    public let audioAuthor = UUID()
    private var sessionTokens: ChatTokens
    let catalog: CodexModelCatalog.Snapshot
    private let process = ChatProcess()
    private let lock = NSLock()
    // The first turn can import several images before we commit a resumable session.
    private var authorSession: String?
    public var runningAuthorSession: String? { lock.withLock { authorSession } }

    private static let unsupportedApprovalMode = OSAllocatedUnfairLock(initialState: false)
    static var noApprovalModeConfig: Bool {
        get { unsupportedApprovalMode.withLock { $0 } }
        set { unsupportedApprovalMode.withLock { $0 = newValue } }
    }

    public init(
        executable: URL, model: String = "", effort: ChatEffort = .medium, projectPath: String, serverCommand: String,
        session: String?, priorTokens: ChatTokens = ChatTokens(), catalog: CodexModelCatalog.Snapshot? = nil
    ) {
        self.executable = executable
        self.model = model
        self.effort = effort
        self.projectPath = projectPath
        self.serverCommand = serverCommand
        self.cliSession = session
        self.sessionTokens = priorTokens
        self.catalog = catalog ?? CodexModelCatalog.load()
    }

    public func close() { process.close() }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        try await send(text, attachments: attachments, context: context, reviewBrief: nil, onEvent: onEvent)
    }

    public func send(
        _ text: String, attachments: [ChatAttachment], context: String?, reviewBrief: String?,
        priorReview: ReviewHold? = nil, heldRevisions: [String: Int]? = nil,
        directorReview: DirectorRequest? = nil,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let sys =
            cliSession == nil
            ? Self.systemPrompt(projectPath: projectPath)
            : nil
        let reviewContext =
            directorReview == nil
            ? context
            : [context, Prompt.text("Runtime/Orchestration/Review/director-handoff")].compactMap { $0 }.joined(
                separator: "\n")
        let (prompt, images) = Self.promptText(
            text, attachments: attachments, context: reviewContext, systemPrompt: sys)
        let projectURL = URL(fileURLWithPath: projectPath)
        let baselineRevisions =
            directorReview == nil ? [:] : DirectorReview.snapshotPlayableRevisions(project: projectURL)
        var delivery = Delivery(
            emit: onEvent, holdChoices: reviewBrief != nil, trackUsage: reviewBrief != nil || directorReview != nil)
        if let brief = reviewBrief, let hold = priorReview, hold.reason == .unavailable,
            text == hold.retryRequest, attachments.isEmpty, cliSession != nil,
            let draft = hold.draft, draft.stage == hold.stage, draft.answer == nil,
            let review = VisualReview(draft, brief: brief), let heldRevisions,
            let store = try? ProjectStore(url: projectURL),
            review.frames.allSatisfy({ frame in
                guard let rev = heldRevisions[frame.scene] else { return false }
                return store.scenes[frame.scene]?.rev == rev
            })
        {
            delivery.card = draft
        } else {
            try await author(prompt, images: images, delivery: &delivery)
        }
        if let brief = reviewBrief, delivery.card != nil {
            try await runVisualReview(brief: brief, priorReview: priorReview, delivery: &delivery)
        } else if let directorReview, delivery.card == nil {
            try await runDirectorReview(directorReview, baselineRevisions: baselineRevisions, delivery: &delivery)
        }
    }

    /// One turn owns its usage, reviewer output and rejected render history.
    /// Only the author can publish an answer or replace an interactive choice.
    struct Delivery {
        let emit: @Sendable (ChatEvent) -> Void
        let holdChoices: Bool
        let trackUsage: Bool
        var card: ChatChoice?
        var usage = ChatUsage(scope: .turn)
        var reviewerText = ""
        // Scoped to this request. A manual retry may have new instructions or a changed brief.
        var attemptedExport = false
        var directorFocus: (sceneID: String, at: Double, strip: Data)?
        var rejectedFrames: [Data: String] = [:]
        mutating func receive(_ event: ChatEvent, reviewing: Bool) {
            guard trackUsage else { emit(event); return }
            switch event {
            case .choice(let c) where !reviewing:
                card = c
                if !holdChoices { emit(event) }
            case .toolStart(_, "export", _) where !reviewing:
                attemptedExport = true
                emit(event)
            case .text(let s) where reviewing: reviewerText += s
            case .usage(let u):
                usage.tokens += u.tokens
                if !reviewing {
                    usage.authorTokens = (usage.authorTokens ?? ChatTokens()) + u.tokens
                    usage.model = u.model
                    usage.contextWindow = u.contextWindow
                }
                if let t = u.modelTime { usage.modelTime = (usage.modelTime ?? 0) + t }
                emit(.usage(usage))
            default: if !reviewing { emit(event) }
            }
        }
    }

    func author(
        _ prompt: String, images: [String], delivery: inout Delivery
    ) async throws {
        let input = Data(prompt.utf8)
        do {
            try await turn(
                input, images: images, approveMCP: !Self.noApprovalModeConfig, delivery: &delivery)
        } catch is UnsupportedApprovalConfig {
            Self.noApprovalModeConfig = true
            try await turn(input, images: images, approveMCP: false, delivery: &delivery)
        }
    }

    func makeReviewDirectory(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return dir
    }

    func readFrames(
        _ prompt: String, schema: JSONValue, images: [String], directory: URL, delivery: inout Delivery
    ) async throws -> String {
        let result = directory.appendingPathComponent("result.json")
        if FileManager.default.fileExists(atPath: result.path) { try FileManager.default.removeItem(at: result) }
        try JSONEncoder().encode(schema).write(to: directory.appendingPathComponent("response.json"))
        delivery.reviewerText = ""
        try await turn(
            Data(prompt.utf8), images: images, approveMCP: false, directory: directory,
            delivery: &delivery)
        return (try? String(contentsOf: result, encoding: .utf8)) ?? delivery.reviewerText
    }

    private struct UnsupportedApprovalConfig: Error {}

    private func turn(
        _ message: Data, images: [String], approveMCP: Bool, directory: URL? = nil,
        delivery: inout Delivery
    ) async throws {
        try Task.checkCancellation()
        let reviewing = directory != nil
        let existingSession = cliSession
        let args =
            reviewing
            ? reviewArguments(images: images) : arguments(resume: cliSession, images: images, approveMCP: approveMCP)
        var env = CLILocator.environment(including: executable)
        env["ARCLIGHT_AUDIO_AUTHOR"] = reviewing ? nil : audioAuthor.uuidString
        defer { lock.withLock { authorSession = nil } }
        let effectiveModel = model.isEmpty ? catalog.current : model
        let ctx = effectiveModel.flatMap { CodexModelCatalog.contextWindow(for: $0, in: catalog) }
        var parser = CodexStreamParser(
            model: effectiveModel, contextWindow: ctx, priorSessionTokens: reviewing ? ChatTokens() : sessionTokens)
        let exit = try await process.run(
            executable: executable, arguments: args, directory: directory ?? URL(fileURLWithPath: projectPath),
            environment: env, input: message, timeout: reviewing ? .seconds(90) : nil
        ) { line in
            let priorID = parser.sessionId
            let events = parser.feed(line)
            if !reviewing, parser.sessionId != priorID {
                lock.withLock { authorSession = parser.sessionId }
            }
            for event in events { delivery.receive(event, reviewing: reviewing) }
        }
        if !reviewing {
            if !parser.lastSessionTokens.isEmpty { sessionTokens = parser.lastSessionTokens }
            if let s = parser.sessionId { cliSession = s }
        }
        if Task.isCancelled || parser.error != nil || exit.status != 0 {
            if existingSession == nil { cliSession = nil }
            try Task.checkCancellation()
            if let error = parser.error { throw ChatAPIError.stream(error) }
            if approveMCP, !parser.started, exit.error.contains("default_tools_approval_mode") {
                throw UnsupportedApprovalConfig()
            }
            throw exit.failure("Codex CLI")
        }
    }
}
