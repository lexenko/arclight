import ArclightPrompts
import Foundation

extension DirectorReview {
    public static func parseColdRead(_ raw: String) throws -> DirectorVerdict.ColdRead {
        let reading: DirectorVerdict.ColdRead = try decode(raw)
        try validateReading(reading)
        return reading
    }

    public static func evaluate(_ raw: String, evidence: Evidence) throws -> Evaluation {
        try validate(decode(raw), evidence: evidence)
    }

    public static func validate(_ verdict: DirectorVerdict, evidence: Evidence) throws -> Evaluation {
        try validateFields(verdict)
        var review = Findings(merged: verdict.findings)
        review.enforcePromises(verdict, evidence: evidence)
        review.enforceChecks(verdict.checks, analysis: evidence.analysis)
        return try review.evaluation(for: verdict, analysis: evidence.analysis)
    }

    private static func decode<T: Decodable>(_ raw: String) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: Data(raw.utf8)) else { throw Failure.invalid }
        return value
    }

    private static func requireText(_ fields: String...) throws {
        for field in fields where field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw Failure.invalid
        }
    }

    private static func validateReading(_ reading: DirectorVerdict.ColdRead) throws {
        try requireText(reading.first3s, reading.expectation, reading.evidence)
    }

    private static func validateFields(_ verdict: DirectorVerdict) throws {
        guard verdict.audioEvidence == "heard" || verdict.audioEvidence == "sheet+stats" else {
            throw Failure.invalid
        }
        guard verdict.verdict == "pass" || verdict.verdict == "revise" else {
            throw Failure.invalid
        }
        try validateReading(verdict.coldRead)
        for key in DirectorVerdict.Checks.CodingKeys.allCases {
            let check = verdict.checks[key]
            guard (0...5).contains(check.score) else { throw Failure.invalid }
            try requireText(check.evidence)
        }
        for promise in verdict.promises {
            guard ["met", "partial", "missed"].contains(promise.status) else { throw Failure.invalid }
            try requireText(promise.ask, promise.evidence)
        }
        for finding in verdict.findings {
            guard finding.at.isFinite, finding.at >= 0 else { throw Failure.invalid }
            try requireText(finding.problem, finding.fix)
        }
    }

    /// Hard failures apply even when the model recommends passing. Preserve all reasons
    /// for diagnostics but give the repair pass at most three actionable findings.
    private struct Findings {
        var merged: [DirectorVerdict.Finding]
        var hardReasons: [String] = []

        mutating func addHardFinding(_ reason: String, at: Double = 0, fix: String) {
            hardReasons.append(reason)
            let lower = reason.lowercased()
            let alreadyCovered = merged.contains {
                $0.problem.lowercased().contains(lower.prefix(24))
            }
            if !alreadyCovered {
                merged.insert(
                    DirectorVerdict.Finding(priority: 1, at: at, problem: reason, fix: fix), at: 0)
            }
        }

        mutating func enforcePromises(_ verdict: DirectorVerdict, evidence: Evidence) {
            for missed in verdict.promises where missed.status == "missed" {
                addHardFinding(
                    "Missed explicit promise: \(missed.ask) (\(missed.evidence))",
                    fix: "Fulfill the explicit ask '\(missed.ask)' directly in picture and sound.")
            }

            // Scoreless open dramatic brief unless silence was explicit.
            if evidence.analysis.expectsMusic && !evidence.analysis.explicitSilence && !evidence.audioState.hasMusic {
                addHardFinding(
                    "Scene is scoreless (no music/score stem) on a \(evidence.analysis.register.label) brief without explicit silence.",
                    fix:
                        "Fulfill the musical brief with role \"music\". Choose the players, rhythm and amount of space for this action. Check the result with picture."
                )
            }

            // Caption crutch: thesis text carries the turning point in narrative/essay/conceptual registers.
            if !evidence.analysis.register.expectsFunctionalText && verdict.coldRead.textCarried
                && !evidence.textNodes.isEmpty
            {
                addHardFinding(
                    "Caption crutch: on-screen text carries the turning point instead of picture and sound.",
                    at: evidence.textNodes.first?.start ?? 0,
                    fix:
                        "Remove explanatory thesis captions and stage the turning point through visual action and sound."
                )
            }
        }

        mutating func enforceChecks(_ checks: DirectorVerdict.Checks, analysis: BriefAnalysis) {
            if !checks.register.pass {
                addHardFinding(
                    "Register mismatch for \(analysis.register.label): \(checks.register.evidence)",
                    fix:
                        "Realign visual world, lighting, and sound restraint/energy to fit \(analysis.register.label)."
                )
            }

            for key in DirectorVerdict.Checks.CodingKeys.allCases where key != .register {
                let check = checks[key]
                guard !check.pass else { continue }
                if key == .music && analysis.explicitSilence { continue }
                let name = key.rawValue
                hardReasons.append("\(name) check failed: \(check.evidence)")
                if merged.isEmpty {
                    merged.append(
                        DirectorVerdict.Finding(
                            priority: 2, at: 0, problem: "\(name) failed: \(check.evidence)",
                            fix: "Address the \(name) defect directly in the cut and re-verify with review_cut."))
                }
            }
        }

        func evaluation(for verdict: DirectorVerdict, analysis: BriefAnalysis) throws -> Evaluation {
            let requested = verdict.verdict == "revise"
            if requested && merged.isEmpty && hardReasons.isEmpty { throw Failure.invalid }
            // Every other failed check already added a hard reason, including register mismatch.
            let silenceException = analysis.explicitSilence && !verdict.checks.music.pass
            let needsRevision = !hardReasons.isEmpty || (requested && !silenceException)
            var effective = verdict
            effective.verdict = needsRevision ? "revise" : "pass"
            effective.findings = needsRevision ? prioritized : []
            let lines = effective.findings.map { finding in
                String(format: "[P%d @ %.1fs] %@ — Fix: %@", finding.priority, finding.at, finding.problem, finding.fix)
            }
            return Evaluation(
                verdict: effective, passed: !needsRevision, findings: effective.findings, hardReasons: hardReasons,
                summary: needsRevision
                    ? lines.joined(separator: "\n") : "Director's Eye passed (\(analysis.register.label)).",
                gapLine: needsRevision
                    ? effective.findings.first?.problem ?? hardReasons.first ?? "unresolved directorial gap" : "",
                revisePrompt: needsRevision ? revisionPrompt(analysis: analysis, lines: lines) : "")
        }

        private var prioritized: [DirectorVerdict.Finding] {
            Array(merged.sorted { ($0.priority, $0.at) < ($1.priority, $1.at) }.prefix(3))
        }

        private func revisionPrompt(analysis: BriefAnalysis, lines: [String]) -> String {
            let data = (try? JSONEncoder().encode(lines)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
            return Prompt.text(
                "Runtime/Orchestration/Review/director-revise",
                ["promises": analysis.summaryText, "observations": data])
        }
    }
}
