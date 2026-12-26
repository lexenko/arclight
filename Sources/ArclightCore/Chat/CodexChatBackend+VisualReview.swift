import Foundation

extension CodexChatBackend {
    private enum ReviewResponseError: String, Error {
        case reading = "The viewer returned an incomplete or invalid description. The artwork has not been judged yet."
        case inspection = "The reviewer did not return a valid assessment for every frame. The draft is saved."
    }

    private enum Inspection {
        case passed, revise(VisualReview.Revision), repeated(String)
    }

    func runVisualReview(brief: String, priorReview: ReviewHold?, delivery: inout Delivery) async throws {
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
                delivery.emit(.choice(card))
                return
            }
            let attempt = VisualAttempt(card: card, pass: pass, emit: delivery.emit)
            guard cliSession != nil else {
                attempt.hold(.unavailable)
                return
            }
            attempt.start()
            guard
                let revision = try await evaluate(
                    review, attempt: attempt, previous: previous, delivery: &delivery)
            else { return }
            guard pass < VisualReview.maxCorrections else {
                attempt.finish(ok: false, revision.feedback)
                attempt.hold(.limit, feedback: revision.feedback)
                return
            }
            previous.append(revision.feedback)
            let action = "Revising automatically · \(pass + 1) of \(VisualReview.maxCorrections)"
            attempt.finish(ok: true, action + "\n" + revision.feedback)
            delivery.card = nil
            do {
                try await author(revision.prompt, images: [], delivery: &delivery)
            } catch {
                // Retain the last reviewed draft even when the author hits a quota limit or is stopped.
                attempt.hold(.missingReplacement, feedback: revision.feedback)
                throw error
            }
            guard let replacement = delivery.card, replacement.stage == card.stage,
                VisualReview(replacement, brief: brief) != nil
            else {
                attempt.hold(.missingReplacement, feedback: revision.feedback)
                return
            }
        }
    }

    /// Every outcome refers to the original card, even if the replacement turn fails.
    private struct VisualAttempt {
        let card: ChatChoice
        let pass: Int
        let emit: @Sendable (ChatEvent) -> Void
        let id = UUID().uuidString

        func start() {
            let step =
                pass == 0
                ? card.stage.label
                : "\(card.stage.label) · correction \(pass) of \(VisualReview.maxCorrections)"
            emit(.toolStart(id: id, name: "visual_review", input: step))
        }

        func finish(ok: Bool, _ summary: String) {
            emit(.toolEnd(id: id, ok: ok, summary: summary, image: nil))
        }

        func hold(_ reason: ReviewHold.Reason, feedback: String = "", detail: String? = nil) {
            emit(
                .reviewHeld(
                    ReviewHold(
                        stage: card.stage, reason: reason, draft: card, feedback: feedback, failureDetail: detail)))
        }
    }

    private func evaluate(
        _ review: VisualReview, attempt: VisualAttempt, previous: [String], delivery: inout Delivery
    ) async throws -> VisualReview.Revision? {
        let result: Inspection
        do {
            result = try await inspect(review, previous: previous, delivery: &delivery)
            try Task.checkCancellation()
        } catch {
            let detail = (error as? ReviewResponseError)?.rawValue
            attempt.finish(ok: false, detail ?? "Independent visual review unavailable.")
            if case VisualReview.Failure.stale = error {
                attempt.hold(.stale)
            } else {
                attempt.hold(.unavailable, detail: detail)
            }
            try Task.checkCancellation()
            return nil
        }
        switch result {
        case .passed:
            attempt.finish(ok: true, "No redraw requested.")
            delivery.emit(.choice(attempt.card))
        case .repeated(let feedback):
            attempt.finish(ok: false, "Previously rejected frames.")
            attempt.hold(.repeated, feedback: feedback)
        case .revise(let revision):
            return revision
        }
        return nil
    }

    private func inspect(
        _ review: VisualReview, previous: [String], delivery: inout Delivery
    ) async throws -> Inspection {
        let dir = try makeReviewDirectory("art-review")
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
                directory: dir, delivery: &delivery)
            do { reading = try review.reading(raw) } catch { throw ReviewResponseError.reading }
            try validate(revisions, project: project)
        }
        let prompt = try review.inspectionPrompt(reading: reading, previous: previous)
        let result = try await readFrames(
            prompt, schema: review.schema, images: images,
            directory: dir, delivery: &delivery)
        try validate(revisions, project: project)
        let assessment: VisualReview.Revision?
        do { assessment = try review.revision(result) } catch { throw ReviewResponseError.inspection }
        guard let revision = assessment else { return .passed }
        delivery.rejectedFrames[fingerprint] = revision.feedback
        return .revise(revision)
    }

    private func validate(_ revisions: [String: Int], project: URL) throws {
        do { try DirectorReview.validateRevisions(revisions, project: project) } catch DirectorReview.Failure.stale {
            throw VisualReview.Failure.stale
        }
    }
}
