import Foundation

extension SoundArcCritic {
    private static func diagnose(
        role: String, lo: Double, hi: Double, context: Context
    ) -> (cause: String, culprits: [String], action: String) {
        let relevant = context.diagnostics.filter { ($0.role ?? "") == role }
        let muted = relevant.filter(\.muted)
        if !muted.isEmpty {
            let ids = muted.map(\.id)
            return (
                "muted (\(ids.joined(separator: ", ")))", ids,
                "unmute \(ids.joined(separator: ", ")) and check the stem mute, re-render and compare the window"
            )
        }
        let excluded = relevant.filter(\.intensityExcluded)
        if !excluded.isEmpty {
            let ids = excluded.map(\.id)
            return (
                "excluded by sound intensity (\(ids.joined(separator: ", ")))", ids,
                "set minimumIntensity or scene soundIntensity to include \(ids.joined(separator: ", "))"
            )
        }
        if !context.missing.isEmpty {
            let ids = relevant.filter { context.missing.contains($0.src) }.map(\.id)
            return (
                "source file missing (\(context.missing.joined(separator: ", ")))",
                ids.isEmpty ? context.missing : ids,
                "restore the missing file or replace the clip, then re-render"
            )
        }
        let loSample = Int(exactly: (lo * Stereo.rate).rounded()) ?? Int.max
        let hiSample = Int(exactly: (hi * Stereo.rate).rounded()) ?? Int.max
        let tracks = context.tracks.filter { $0.role == role }
        let overlapping = tracks.filter { $0.start < hiSample && $0.range.upperBound > loSample }
        if !tracks.isEmpty, overlapping.isEmpty {
            let ids = tracks.map(\.id)
            return (
                "outside the required window (\(ids.joined(separator: ", ")))", ids,
                "move or extend the \(role) clip into \(Format.number(lo))–\(Format.number(hi))s"
            )
        }
        if !overlapping.isEmpty {
            let ids = overlapping.prefix(6).map(\.id)
            return (
                "audio in the window is silent or near zero gain", Array(ids),
                "raise the clip gain, check automation/fades, or recompose the \(role) part"
            )
        }
        return (
            "no \(role) clip in the scene", [],
            "compose or place a \(role) part across \(Format.number(lo))–\(Format.number(hi))s"
        )
    }

    static func checkRequired(_ req: SoundArc.Required, context: Context) -> CheckResult {
        var result = CheckResult()
        guard req.from.isFinite, req.to.isFinite, req.to >= req.from, (0...1).contains(req.minActive) else {
            result.unavailable.append("invalid required \(req.role) window")
            return result
        }
        let label = "\(req.role) \(Self.label(req.from, req.to))"
        guard let window = Window(from: req.from, to: req.to, duration: context.duration, minimum: 0.05) else {
            let diagnosis = diagnose(role: req.role, lo: req.from, hi: req.to, context: context)
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music, title: "required \(req.role) lies outside the scene",
                    detail: "requested \(label) on a \(Format.number(context.duration))s timeline",
                    window: req.from...req.to, culprits: diagnosis.culprits, observed: "window outside scene",
                    expected: "an audible \(req.role) window inside the scene",
                    action: "fix the arc window or extend the scene", compare: nil, score: 100))
            return result
        }
        if req.to > context.duration + 0.05 {
            result.unavailable.append(
                "required \(req.role) window ends after the timeline; measured only \(Format.number(window.seconds.lowerBound))–\(Format.number(window.seconds.upperBound))s"
            )
        }
        let group = context.sum(in: window.samples) { $0.role == req.role }
        let levels = activityLevels(group)
        let audible = levels.filter { $0 > -55 }
        let expected = "≥ \(Int((req.minActive * 100).rounded()))% active windows"
        guard !audible.isEmpty else {
            let diagnosis = diagnose(
                role: req.role, lo: window.seconds.lowerBound, hi: window.seconds.upperBound, context: context)
            let missing = levels.isEmpty
            let peak = percentile(levels, 1)
            let detail = missing ? "" : " (peak \(Format.number(peak.isFinite ? peak : -120)) LUFS)"
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music,
                    title: "required \(req.role) \(missing ? "missing" : "silent") at \(window.label)",
                    detail: diagnosis.cause + detail, window: window.seconds, culprits: diagnosis.culprits,
                    observed: missing ? "no audible \(req.role) PCM" : "all windows below −55 LUFS",
                    expected: expected, action: diagnosis.action, compare: context.comparison(window.seconds),
                    score: 100))
            return result
        }
        let activity = MusicActivity(
            levels: levels, p95: percentile(audible, 0.95), sampleCount: group.count, span: window.span)
        let ids = context.contributors(in: window.samples, above: -100) { $0.role == req.role }.map(\.id)
        if activity.brief || activity.ratio + 0.0001 < req.minActive {
            result.findings.append(
                activity.finding(for: req, window: window, ids: ids, expected: expected, context: context))
        } else {
            result.passes.append(
                String(
                    format: "%@ present %@: %.0f%% active, P95 %.1f LUFS, %d clip(s)%@",
                    req.role, window.label, activity.ratio * 100, activity.p95, ids.count,
                    ids.isEmpty ? "" : " [\(ids.joined(separator: ", "))]"))
        }
        return result
    }

    private static func activityLevels(_ group: Stereo) -> [Double] {
        guard group.count > 0, group.peak > 1e-6 else { return [] }
        let weighted = Loudness.kWeighted(group)
        let window = min(group.count, MusicActivity.frames)
        return stride(from: 0, through: group.count - window, by: MusicActivity.hop).map {
            Loudness.level(weighted, $0..<($0 + window))
        }
    }

    private struct MusicActivity {
        static let frames = Int(0.1 * Stereo.rate)
        static let hop = Int(0.02 * Stereo.rate)
        let count: Int
        let activeCount: Int
        let ratio: Double
        let activeTime: Double
        let p95: Double
        let brief: Bool

        init(levels: [Double], p95: Double, sampleCount: Int, span: Double) {
            self.p95 = p95
            count = levels.count
            let gate = max(-55, p95 - 30)
            // Count quiet authored rests in the denominator.
            let flags = levels.map { $0 > -55 && $0 >= gate }
            activeCount = flags.filter { $0 }.count
            ratio = Double(activeCount) / Double(count)
            let clusters = runs(count: count, allowingGap: 1) { flags[$0] }
            let step = Double(Self.hop) / Stereo.rate
            let duration = Double(min(sampleCount, Self.frames)) / Stereo.rate
            activeTime = clusters.reduce(0.0) { sum, cluster in
                sum + min(Double(cluster.upperBound - cluster.lowerBound) * step + duration, span)
            }
            brief = activeCount <= 5 || (clusters.count <= 1 && activeTime < min(0.35, span * 0.5) - 1e-6)
        }

        func finding(
            for req: SoundArc.Required, window: Window, ids: [String], expected: String, context: Context
        ) -> Finding {
            let compare = context.comparison(window.seconds)
            if brief {
                return Finding(
                    severity: .violation, kind: .music,
                    title: "required \(req.role) is only a brief click at \(window.label)",
                    detail: "a single short attack is not a sustained \(req.role) cue",
                    window: window.seconds, culprits: ids,
                    observed:
                        "\(activeCount) active 100 ms windows (~\(Format.number(activeTime.rounded(places: 2)))s sounding)",
                    expected: expected + " across the span",
                    action:
                        "add sustained developing voices across the window or move the accent out of the music role; check the whole window with picture",
                    compare: compare, score: 95)
            }
            let diagnosis = diagnose(
                role: req.role, lo: window.seconds.lowerBound, hi: window.seconds.upperBound, context: context)
            let cause =
                ids.isEmpty
                ? diagnosis.cause
                : "\(req.role) is present only part of the window (\(ids.joined(separator: ", ")))"
            return Finding(
                severity: .violation, kind: .music,
                title: "required \(req.role) too sparse at \(window.label)", detail: cause, window: window.seconds,
                culprits: ids.isEmpty ? diagnosis.culprits : ids,
                observed: String(
                    format: "%.0f%% active (%d/%d windows), P95 %.1f LUFS", ratio * 100, activeCount, count, p95),
                expected: expected,
                action:
                    "extend or sustain the \(req.role) cue across the quiet part of the window; keep any intended rest honest",
                compare: compare, score: 90 + (req.minActive - ratio) * 10)
        }
    }
}
