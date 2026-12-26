import Foundation

extension CodexChatBackend {
    private enum DirectorInspection {
        case passed(String), revise(DirectorReview.Evaluation), repeated(String)
    }

    func runDirectorReview(
        _ request: DirectorRequest, baselineRevisions: [String: Int], delivery: inout Delivery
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
            delivery.emit(.toolStart(id: id, name: "director_eye", input: step))
            let result: DirectorInspection
            do {
                result = try await inspectDirector(
                    sceneID: targetSceneID, request: request, previous: previous, delivery: &delivery)
                try Task.checkCancellation()
            } catch {
                try Task.checkCancellation()
                let detail = Self.reviewFailure(error)
                delivery.emit(.toolEnd(id: id, ok: false, summary: detail, image: nil))
                delivery.emit(.notice("Director's Eye could not finish (\(detail)) Delivering the current cut as-is."))
                return
            }
            switch result {
            case .passed(let summary):
                delivery.emit(.toolEnd(id: id, ok: true, summary: summary, image: nil))
                return
            case .repeated(let gap):
                delivery.emit(.toolEnd(id: id, ok: false, summary: "Cut unchanged after repair: \(gap)", image: nil))
                delivery.emit(.notice("Director's Eye still flags: \(gap)"))
                return
            case .revise(let evaluation):
                guard pass < DirectorReview.maxRepairs, cliSession != nil else {
                    delivery.emit(.toolEnd(id: id, ok: false, summary: evaluation.summary, image: nil))
                    delivery.emit(.notice("Director's Eye still flags: \(evaluation.gapLine)"))
                    return
                }
                guard ContinuousClock.now < repairDeadline else {
                    delivery.emit(.toolEnd(id: id, ok: false, summary: evaluation.summary, image: nil))
                    delivery.emit(.notice("Automatic repair window ended. Still flagged: \(evaluation.gapLine)"))
                    return
                }
                if delivery.attemptedExport {
                    delivery.emit(
                        .notice(
                            "Earlier exports may predate these edits. Export the reviewed cut for the latest version."))
                    delivery.attemptedExport = false
                }
                previous.append(evaluation.summary)
                let action = "Repairing automatically · \(pass + 1) of \(DirectorReview.maxRepairs)"
                delivery.emit(.toolEnd(id: id, ok: true, summary: action + "\n" + evaluation.summary, image: nil))
                let beforeRepair = DirectorReview.snapshotPlayableRevisions(project: project)
                guard try await repair(evaluation, delivery: &delivery) else { return }
                if let refreshed = try? ProjectStore(url: project),
                    let next = DirectorReview.targetScene(in: refreshed, before: beforeRepair)
                {
                    targetSceneID = next
                }
            }
        }
    }

    private static func reviewFailure(_ error: Error) -> String {
        switch error {
        case DirectorReview.Failure.stale: return "The scene changed during review."
        case DirectorReview.Failure.invalid: return "Reviewer returned incomplete or invalid evidence."
        default: return "Independent Director's Eye review unavailable."
        }
    }

    private func repair(_ evaluation: DirectorReview.Evaluation, delivery: inout Delivery) async throws -> Bool {
        do {
            try await author(evaluation.revisePrompt, images: [], delivery: &delivery)
            return delivery.card == nil
        } catch {
            try Task.checkCancellation()
            delivery.emit(
                .notice(
                    "Director's Eye repair interrupted; delivering current cut. Still flagged: \(evaluation.gapLine)"))
            return false
        }
    }

    private func inspectDirector(
        sceneID: String, request: DirectorRequest, previous: [String], delivery: inout Delivery
    ) async throws -> DirectorInspection {
        let dir = try makeReviewDirectory("director-eye")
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

        let coldRead: DirectorVerdict.ColdRead?
        if previous.isEmpty {
            coldRead = try await readDirectorResponse(
                DirectorReview.coldReadPrompt(evidence: evidence), schema: DirectorReview.coldReadSchema,
                images: evidence.coldReadImagePaths, directory: dir, revisions: evidence.revisions,
                delivery: &delivery, parse: DirectorReview.parseColdRead)
        } else {
            coldRead = nil
        }
        let prompt =
            DirectorReview.inspectionPrompt(evidence: evidence, coldRead: coldRead, previous: previous) + focusHint
        let evaluation = try await readDirectorResponse(
            prompt, schema: DirectorReview.verdictSchema, images: images, directory: dir, revisions: evidence.revisions,
            delivery: &delivery
        ) { try DirectorReview.evaluate($0, evidence: evidence) }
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

    /// Retry only a malformed answer, once. A stale revision invalidates both readings.
    private func readDirectorResponse<T>(
        _ prompt: String, schema: JSONValue, images: [String], directory: URL, revisions: [String: Int],
        delivery: inout Delivery, parse: (String) throws -> T
    ) async throws -> T {
        for attempt in 0..<2 {
            let raw = try await readFrames(
                prompt, schema: schema, images: images, directory: directory, delivery: &delivery)
            try DirectorReview.validateRevisions(revisions, project: URL(fileURLWithPath: projectPath))
            do { return try parse(raw) } catch DirectorReview.Failure.invalid where attempt == 0 { continue }
        }
        throw DirectorReview.Failure.invalid
    }
}
