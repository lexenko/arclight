import ArclightPrompts
import Foundation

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
    private let catalog: CodexModelCatalog.Snapshot
    private var process: Process?
    private let lock = NSLock()
    // The first turn can import several images before we commit a resumable session.
    private var authorSession: String?
    public var runningAuthorSession: String? { lock.withLock { authorSession } }

    nonisolated(unsafe) static var noApprovalModeConfig = false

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

    public func close() {
        lock.lock()
        let p = process
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    static func tomlString(_ s: String) -> String {
        var out = "\""
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        out += "\""
        return out
    }

    public static func editorArguments(projectPath: String) -> [String] {
        ["mcp", "--project", projectPath, "--chat", "--native-image-gen"]
    }

    func arguments(resume: String?, images: [String] = [], approveMCP: Bool = true) -> [String] {
        var editor = Self.editorArguments(projectPath: projectPath)
        let selected = model.isEmpty ? catalog.current : model
        if let selected, catalog.models.first(where: { $0.id == selected })?.inputModalities?.contains("audio") == true
        {
            editor.append("--audio-input")
        }
        let mcpArgs = editor.map(Self.tomlString)
            .joined(separator: ",")
        var a = ["exec", "--json", "--skip-git-repo-check"]
        a += EditorToolIsolation.codexArguments()
        a += [
            "-c", "sandbox_mode=\"read-only\"",
            "-c", "model_reasoning_effort=\(Self.tomlString(effort.rawValue))",
            "-c", "mcp_servers.arclight.command=\(Self.tomlString(serverCommand))",
            "-c", "mcp_servers.arclight.args=[\(mcpArgs)]",
            "-c", "mcp_servers.arclight.enabled=true",
            "-c", "mcp_servers.arclight.required=true",
            "-c", "mcp_servers.arclight.env_vars=[\"ARCLIGHT_AUDIO_AUTHOR\"]",
        ]
        if let window = earlyCompactionWindow, (32000...100000000).contains(window) {
            a += ["-c", "model_auto_compact_token_limit=\(window * 4 / 5)"]
        }
        if approveMCP {
            a += ["-c", "mcp_servers.arclight.default_tools_approval_mode=\"approve\""]
        }
        if !model.isEmpty {
            a += ["--model", model]
        }
        let imageArgs = images.flatMap { ["--image", $0] }
        if let resume {
            a += ["resume"] + imageArgs + [resume, "-"]
        } else {
            a += imageArgs + ["-"]
        }
        return a
    }

    public static func systemPrompt(projectPath: String) -> String {
        let instructions = Prompt.text("Runtime/Providers/codex") + "\n" + EditorToolIsolation.codexInstructions
        return ChatPrompt.system(instructions: instructions, projectPath: projectPath)
    }

    static func promptText(
        _ text: String, attachments: [ChatAttachment], context: String?, systemPrompt: String?
    ) -> (prompt: String, images: [String]) {
        var parts: [String] = []
        if let systemPrompt, !systemPrompt.isEmpty {
            parts.append("<arclight_instructions>\n\(systemPrompt)\n</arclight_instructions>")
        }
        if let context, !context.isEmpty {
            parts.append(context)
        }
        var images: [String] = []
        var notes: [String] = []
        for a in attachments {
            var note = "- \(a.name): \(a.path)"
            switch a.kind {
            case .image:
                if FileManager.default.isReadableFile(atPath: a.path) {
                    images.append(a.path)
                } else {
                    note += " (couldn't be read as an image)"
                }
            case .text:
                if let d = try? Data(contentsOf: URL(fileURLWithPath: a.path)) {
                    var s = String(decoding: d, as: UTF8.self)
                    if s.count > ChatAttachment.maxTextChars {
                        s = String(s.prefix(ChatAttachment.maxTextChars)) + "\n… (cut here)"
                    }
                    parts.append("<file name=\"\(a.name)\">\n\(s)\n</file>")
                }
            case .pdf:
                parts.append("[Attached PDF file at \(a.path)]")
            case .file:
                note += " (not readable in the chat; import it to use it)"
            }
            notes.append(note)
        }
        if !notes.isEmpty {
            let header = Prompt.text(
                "Runtime/Orchestration/attachments", ["files": attachments.count == 1 ? "this file" : "these files"])
            parts.append(([header] + notes).joined(separator: "\n"))
        }
        if !text.isEmpty || parts.isEmpty {
            parts.append(text)
        }
        return (parts.joined(separator: "\n\n"), images)
    }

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
            holdChoices: reviewBrief != nil, trackUsage: reviewBrief != nil || directorReview != nil)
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
            try await author(prompt, images: images, delivery: &delivery, onEvent: onEvent)
        }
        if let brief = reviewBrief, delivery.card != nil {
            var previous: [String] = []
            if let priorReview, priorReview.stage == delivery.card?.stage, priorReview.needsRevision,
                !priorReview.feedback.isEmpty
            {
                previous.append(priorReview.feedback)
            }
            for pass in 0...VisualReview.maxCorrections {
                try Task.checkCancellation()
                guard let card = delivery.card else { return }
                guard let review = VisualReview(card, brief: brief) else {
                    onEvent(.choice(card))
                    return
                }
                func hold(_ reason: ReviewHold.Reason, feedback: String = "", detail: String? = nil) {
                    onEvent(
                        .reviewHeld(
                            ReviewHold(
                                stage: card.stage, reason: reason, draft: card, feedback: feedback,
                                failureDetail: detail)))
                }
                guard cliSession != nil else {
                    hold(.unavailable)
                    return
                }
                let id = UUID().uuidString
                let step =
                    pass == 0
                    ? card.stage.label : "\(card.stage.label) · correction \(pass) of \(VisualReview.maxCorrections)"
                onEvent(.toolStart(id: id, name: "visual_review", input: step))
                let result: Inspection
                do {
                    result = try await inspect(review, previous: previous, delivery: &delivery, onEvent: onEvent)
                    try Task.checkCancellation()
                } catch {
                    let detail = (error as? ReviewResponseError)?.rawValue
                    onEvent(
                        .toolEnd(
                            id: id, ok: false, summary: detail ?? "Independent visual review unavailable.", image: nil)
                    )
                    if case VisualReview.Failure.stale = error {
                        hold(.stale)
                    } else {
                        hold(.unavailable, detail: detail)
                    }
                    try Task.checkCancellation()
                    return
                }
                let revision: VisualReview.Revision
                switch result {
                case .passed:
                    onEvent(.toolEnd(id: id, ok: true, summary: "No redraw requested.", image: nil))
                    onEvent(.choice(card))
                    return
                case .repeated(let feedback):
                    onEvent(.toolEnd(id: id, ok: false, summary: "Previously rejected frames.", image: nil))
                    hold(.repeated, feedback: feedback)
                    return
                case .revise(let notes):
                    revision = notes
                }
                guard pass < VisualReview.maxCorrections else {
                    onEvent(.toolEnd(id: id, ok: false, summary: revision.feedback, image: nil))
                    hold(.limit, feedback: revision.feedback)
                    return
                }
                previous.append(revision.feedback)
                let action = "Revising automatically · \(pass + 1) of \(VisualReview.maxCorrections)"
                onEvent(.toolEnd(id: id, ok: true, summary: action + "\n" + revision.feedback, image: nil))
                delivery.card = nil
                do {
                    try await author(revision.prompt, images: [], delivery: &delivery, onEvent: onEvent)
                } catch {
                    // Retain the last reviewed draft even when the author hits a quota limit or is stopped.
                    hold(.missingReplacement, feedback: revision.feedback)
                    throw error
                }
                guard let replacement = delivery.card, replacement.stage == card.stage,
                    VisualReview(replacement, brief: brief) != nil
                else {
                    hold(.missingReplacement, feedback: revision.feedback)
                    return
                }
            }
            return
        }
        if let directorRequest = directorReview, delivery.card == nil {
            try await runDirectorReview(
                directorRequest, baselineRevisions: baselineRevisions, delivery: &delivery, onEvent: onEvent)
        }
    }

    private struct Delivery {
        let holdChoices: Bool
        let trackUsage: Bool
        var card: ChatChoice?
        var usage = ChatUsage(scope: .turn)
        var reviewerText = ""
        // Scoped to this request. A manual retry may have new instructions or a changed brief.
        var attemptedExport = false
        var directorFocus: (sceneID: String, at: Double, strip: Data)?
        var rejectedFrames: [Data: String] = [:]
        mutating func receive(_ event: ChatEvent, reviewing: Bool, emit: (ChatEvent) -> Void) {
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

    private func author(
        _ prompt: String, images: [String], delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let input = Data(prompt.utf8)
        do {
            try await turn(
                input, images: images, approveMCP: !Self.noApprovalModeConfig, delivery: &delivery, onEvent: onEvent)
        } catch is UnsupportedApprovalConfig {
            Self.noApprovalModeConfig = true
            try await turn(input, images: images, approveMCP: false, delivery: &delivery, onEvent: onEvent)
        }
    }

    private enum ReviewResponseError: String, Error {
        case reading = "The viewer returned an incomplete or invalid description. The artwork has not been judged yet."
        case inspection = "The reviewer did not return a valid assessment for every frame. The draft is saved."
    }

    private enum Inspection {
        case passed, revise(VisualReview.Revision), repeated(String)
    }

    private enum DirectorInspection {
        case passed(String), revise(DirectorReview.Evaluation), repeated(String)
    }

    private func runDirectorReview(
        _ request: DirectorRequest, baselineRevisions: [String: Int], delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        let project = URL(fileURLWithPath: projectPath)
        guard let store = try? ProjectStore(url: project),
            var targetSceneID = DirectorReview.targetScene(in: store, before: baselineRevisions)
        else { return }
        var previous: [String] = []
        let repairDeadline = ContinuousClock.now.advanced(by: .seconds(240))
        for pass in 0...DirectorReview.maxRepairs {
            try Task.checkCancellation()
            let id = UUID().uuidString
            let step =
                pass == 0
                ? targetSceneID : "\(targetSceneID) · repair \(pass) of \(DirectorReview.maxRepairs)"
            onEvent(.toolStart(id: id, name: "director_eye", input: step))
            let result: DirectorInspection
            do {
                result = try await inspectDirector(
                    sceneID: targetSceneID, request: request, previous: previous, delivery: &delivery, onEvent: onEvent)
                try Task.checkCancellation()
            } catch {
                try Task.checkCancellation()
                let detail: String
                switch error {
                case DirectorReview.Failure.stale:
                    detail = "The scene changed during review."
                case DirectorReview.Failure.invalid:
                    detail = "Reviewer returned incomplete or invalid evidence."
                default:
                    detail = "Independent Director's Eye review unavailable."
                }
                onEvent(.toolEnd(id: id, ok: false, summary: detail, image: nil))
                onEvent(.notice("Director's Eye could not finish (\(detail)) Delivering the current cut as-is."))
                return
            }
            switch result {
            case .passed(let summary):
                onEvent(.toolEnd(id: id, ok: true, summary: summary, image: nil))
                return
            case .repeated(let gap):
                onEvent(.toolEnd(id: id, ok: false, summary: "Cut unchanged after repair: \(gap)", image: nil))
                onEvent(.notice("Director's Eye still flags: \(gap)"))
                return
            case .revise(let evaluation):
                guard pass < DirectorReview.maxRepairs, cliSession != nil else {
                    onEvent(.toolEnd(id: id, ok: false, summary: evaluation.summary, image: nil))
                    onEvent(.notice("Director's Eye still flags: \(evaluation.gapLine)"))
                    return
                }
                guard ContinuousClock.now < repairDeadline else {
                    onEvent(.toolEnd(id: id, ok: false, summary: evaluation.summary, image: nil))
                    onEvent(.notice("Automatic repair window ended. Still flagged: \(evaluation.gapLine)"))
                    return
                }
                if delivery.attemptedExport {
                    onEvent(
                        .notice(
                            "Earlier exports may predate these edits. Export the reviewed cut for the latest version."))
                    delivery.attemptedExport = false
                }
                previous.append(evaluation.summary)
                let action = "Repairing automatically · \(pass + 1) of \(DirectorReview.maxRepairs)"
                onEvent(.toolEnd(id: id, ok: true, summary: action + "\n" + evaluation.summary, image: nil))
                let beforeRepair = DirectorReview.snapshotPlayableRevisions(project: project)
                do {
                    try await author(evaluation.revisePrompt, images: [], delivery: &delivery, onEvent: onEvent)
                } catch {
                    try Task.checkCancellation()
                    onEvent(
                        .notice(
                            "Director's Eye repair interrupted; delivering current cut. Still flagged: \(evaluation.gapLine)"
                        ))
                    return
                }
                if delivery.card != nil { return }
                if let refreshed = try? ProjectStore(url: project),
                    let next = DirectorReview.targetScene(in: refreshed, before: beforeRepair)
                {
                    targetSceneID = next
                }
            }
        }
    }

    private func inspectDirector(
        sceneID: String, request: DirectorRequest, previous: [String], delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> DirectorInspection {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("director-eye-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = URL(fileURLWithPath: projectPath)
        let evidence = try DirectorReview.renderEvidence(
            sceneID: sceneID, project: project, directory: dir, request: request)
        var images = evidence.allImagePaths
        var focusHint = ""
        let gap = delivery.rejectedFrames[evidence.fingerprint]
        if let focus = delivery.directorFocus, focus.sceneID == sceneID {
            let strip = try DirectorReview.repairStrip(sceneID: sceneID, project: project, at: focus.at)
            try DirectorReview.validateRevisions(evidence.revisions, project: project)
            if let gap, strip == focus.strip { return .repeated(gap) }
            let path = dir.appendingPathComponent("repair.jpg")
            try strip.write(to: path)
            images.append(path.path)
            focusHint =
                "\nThe final image is a timestamped sequence around the previous concern. Read it in order and judge the change in context."
        } else if let gap {
            return .repeated(gap)
        }

        var coldRead: DirectorVerdict.ColdRead?
        if previous.isEmpty {
            let prompt = DirectorReview.coldReadPrompt(evidence: evidence)
            for attempt in 0..<2 {
                let raw = try await readFrames(
                    prompt, schema: DirectorReview.coldReadSchema, images: evidence.coldReadImagePaths,
                    directory: dir, delivery: &delivery, onEvent: onEvent)
                try DirectorReview.validateRevisions(evidence.revisions, project: project)
                do {
                    coldRead = try DirectorReview.parseColdRead(raw)
                    break
                } catch DirectorReview.Failure.invalid where attempt == 0 {
                    continue
                }
            }
        }

        let prompt =
            DirectorReview.inspectionPrompt(evidence: evidence, coldRead: coldRead, previous: previous) + focusHint
        var evaluated: DirectorReview.Evaluation?
        for attempt in 0..<2 {
            let raw = try await readFrames(
                prompt, schema: DirectorReview.verdictSchema, images: images,
                directory: dir, delivery: &delivery, onEvent: onEvent)
            try DirectorReview.validateRevisions(evidence.revisions, project: project)
            do {
                evaluated = try DirectorReview.evaluate(raw, evidence: evidence)
                break
            } catch DirectorReview.Failure.invalid where attempt == 0 {
                continue
            }
        }
        guard let evaluation = evaluated else { throw DirectorReview.Failure.invalid }
        if evaluation.passed { return .passed(evaluation.summary) }
        delivery.directorFocus = nil
        if previous.count < DirectorReview.maxRepairs, let at = evaluation.findings.first?.at {
            let strip = try DirectorReview.repairStrip(sceneID: sceneID, project: project, at: at)
            try DirectorReview.validateRevisions(evidence.revisions, project: project)
            delivery.directorFocus = (sceneID, at, strip)
        }
        delivery.rejectedFrames[evidence.fingerprint] = evaluation.gapLine
        return .revise(evaluation)
    }

    private func inspect(
        _ review: VisualReview, previous: [String], delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> Inspection {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("art-review-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = URL(fileURLWithPath: projectPath)
        let (revisions, fingerprint) = try review.render(project: project, directory: dir)
        if let feedback = delivery.rejectedFrames[fingerprint] { return .repeated(feedback) }
        let images = review.frames.indices.map { dir.appendingPathComponent("\($0).jpg").path }
        // Both readers see the same render. No author turn or second render between them.
        var reading: [String]?
        if previous.isEmpty {
            let raw = try await readFrames(
                review.readingPrompt, schema: review.readingSchema, images: images,
                directory: dir, delivery: &delivery, onEvent: onEvent)
            do { reading = try review.reading(raw) } catch { throw ReviewResponseError.reading }
            try validate(revisions, project: project)
        }
        let prompt = try review.inspectionPrompt(reading: reading, previous: previous)
        let result = try await readFrames(
            prompt, schema: review.schema, images: images,
            directory: dir, delivery: &delivery, onEvent: onEvent)
        try validate(revisions, project: project)
        let assessment: VisualReview.Revision?
        do { assessment = try review.revision(result) } catch { throw ReviewResponseError.inspection }
        guard let revision = assessment else { return .passed }
        delivery.rejectedFrames[fingerprint] = revision.feedback
        return .revise(revision)
    }

    private func validate(_ revisions: [String: Int], project: URL) throws {
        let store = try ProjectStore(url: project)
        for (id, rev) in revisions where try store.scene(id).rev != rev { throw VisualReview.Failure.stale }
    }

    private func readFrames(
        _ prompt: String, schema: JSONValue, images: [String], directory: URL, delivery: inout Delivery,
        onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws -> String {
        let result = directory.appendingPathComponent("result.json")
        if FileManager.default.fileExists(atPath: result.path) { try FileManager.default.removeItem(at: result) }
        try JSONEncoder().encode(schema).write(to: directory.appendingPathComponent("response.json"))
        delivery.reviewerText = ""
        try await turn(
            Data(prompt.utf8), images: images, approveMCP: false, directory: directory,
            delivery: &delivery, onEvent: onEvent)
        return (try? String(contentsOf: result, encoding: .utf8)) ?? delivery.reviewerText
    }

    func reviewArguments(images: [String]) -> [String] {
        var args = [
            "exec", "--json", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
            "--sandbox", "read-only", "--output-schema", "response.json", "--output-last-message", "result.json",
        ]
        for feature in EditorToolIsolation.codexDisabledFeatures + ["image_generation"] {
            args += ["--disable", feature]
        }
        for override in EditorToolIsolation.codexConfigOverrides { args += ["-c", override] }
        args += ["-c", "model_reasoning_effort=\"medium\""]
        if !model.isEmpty { args += ["--model", model] }
        return args + images.flatMap { ["--image", $0] } + ["-"]
    }

    private struct UnsupportedApprovalConfig: Error {}

    private func turn(
        _ message: Data, images: [String], approveMCP: Bool, directory: URL? = nil,
        delivery: inout Delivery, onEvent: @escaping @Sendable (ChatEvent) -> Void
    ) async throws {
        try Task.checkCancellation()
        let reviewing = directory != nil
        let existingSession = cliSession
        let p = Process()
        p.executableURL = executable
        p.arguments =
            reviewing
            ? reviewArguments(images: images) : arguments(resume: cliSession, images: images, approveMCP: approveMCP)
        p.currentDirectoryURL = directory ?? URL(fileURLWithPath: projectPath)
        var env = ProcessInfo.processInfo.environment
        let binDir = executable.deletingLastPathComponent().path
        env["PATH"] =
            binDir.isEmpty ? CLILocator.searchPath(env["PATH"]) : "\(binDir):\(CLILocator.searchPath(env["PATH"]))"
        env["ARCLIGHT_AUDIO_AUTHOR"] = reviewing ? nil : audioAuthor.uuidString
        p.environment = env
        let input = Pipe(), output = Pipe(), errors = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = errors
        let exitWaiter = ProcessExitWaiter(p)
        lock.withLock { process = p }
        signal(SIGPIPE, SIG_IGN)
        defer {
            lock.withLock {
                process = nil
                authorSession = nil
            }
        }
        try p.run()
        let timeout: Task<Void, Never>? =
            reviewing
            ? Task {
                do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
                if p.isRunning { p.terminate() }
            } : nil
        defer { timeout?.cancel() }
        try? input.fileHandleForWriting.write(contentsOf: message)
        try? input.fileHandleForWriting.close()

        let stderr = LockedText()
        errors.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { stderr.append(d) }
        }
        let effectiveModel = model.isEmpty ? catalog.current : model
        let ctx = effectiveModel.flatMap { CodexModelCatalog.contextWindow(for: $0, in: catalog) }
        var parser = CodexStreamParser(
            model: effectiveModel, contextWindow: ctx, priorSessionTokens: reviewing ? ChatTokens() : sessionTokens)
        try await withTaskCancellationHandler {
            for try await line in output.fileHandleForReading.bytes.lines {
                let priorID = parser.sessionId
                let events = parser.feed(Data(line.utf8))
                if !reviewing, parser.sessionId != priorID {
                    lock.withLock { authorSession = parser.sessionId }
                }
                for e in events { delivery.receive(e, reviewing: reviewing, emit: onEvent) }
            }
        } onCancel: { [weak p] in
            p?.terminate()
        }
        await exitWaiter.wait()
        errors.fileHandleForReading.readabilityHandler = nil
        let rest = errors.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty { stderr.append(rest) }
        if !reviewing {
            if !parser.lastSessionTokens.isEmpty { sessionTokens = parser.lastSessionTokens }
            if let s = parser.sessionId { cliSession = s }
        }
        if Task.isCancelled {
            if existingSession == nil { cliSession = nil }
            throw CancellationError()
        }
        if let e = parser.error {
            if existingSession == nil { cliSession = nil }
            throw ChatAPIError.stream(e)
        }
        if p.terminationStatus != 0 {
            let err = stderr.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if existingSession == nil { cliSession = nil }
            if approveMCP, !parser.started, err.contains("default_tools_approval_mode") {
                throw UnsupportedApprovalConfig()
            }
            throw ChatAPIError.stream(
                err.isEmpty ? "Codex CLI exited with status \(p.terminationStatus)" : String(err.suffix(500)))
        }
    }
}
