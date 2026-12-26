import Foundation

extension SoundArcCritic {
    static func checkForeground(_ fg: SoundArc.Foreground, context: Context) -> CheckResult {
        var result = CheckResult()
        guard fg.from.isFinite, fg.to.isFinite, fg.from <= fg.to else {
            result.unavailable.append("invalid foreground window for '\(fg.id)'")
            return result
        }
        let label = "foreground '\(fg.id)' \(Self.label(fg.from, fg.to))"
        guard context.tracks.contains(where: { $0.id == fg.id }) else {
            let cause = missingForeground(fg.id, context: context)
            result.findings.append(
                Finding(
                    severity: .unknown, kind: .masking, title: "\(label) unavailable",
                    detail: cause, window: fg.from...fg.to, culprits: [fg.id],
                    observed: cause, expected: "an audible foreground to measure",
                    action:
                        "restore or unmute '\(fg.id)' (or fix the foreground id), then re-check; no gain vote from a silent target",
                    compare: nil, score: 10))
            result.unavailable.append("\(label): \(cause)")
            return result
        }
        guard
            let window = result.window(
                from: fg.from, to: fg.to, duration: context.duration, minimum: 0.02, label: label)
        else { return result }
        let targetSlice = context.sum(in: window.samples) { $0.id == fg.id }
        guard targetSlice.count > 0, targetSlice.peak > 1e-5, rmsDB(targetSlice) > -90 else {
            result.findings.append(
                Finding(
                    severity: .unknown, kind: .masking, title: "\(label) is silent",
                    detail: "target has no measurable energy in the window; masking would not be evidence",
                    window: window.seconds, culprits: [fg.id], observed: "silent target",
                    expected: "audible foreground energy",
                    action:
                        "move the foreground into the window or raise it before judging masking; no gain vote from a silent target",
                    compare: nil, score: 10))
            result.unavailable.append("\(label): target is silent in this window")
            return result
        }
        let restSlice = context.sum(in: window.samples) { $0.id != fg.id }
        guard let target = Spectrum(targetSlice), let rest = Spectrum(restSlice),
            target.powers.count == rest.powers.count
        else {
            result.unavailable.append("\(label): spectral transform unavailable")
            return result
        }
        let metrics = zip(target.powers, rest.powers).map { FrameMetric(target: $0, rest: $1) }
        let masked = runs(count: metrics.count) { metrics[$0].masked }
            .filter { Spectrum.duration(of: $0) >= 0.15 - 1e-6 }
            .sorted { a, b in
                a.count == b.count ? a.lowerBound < b.lowerBound : a.count > b.count
            }
        if masked.isEmpty {
            let deltas = metrics.filter { $0.share > 0 && !$0.masked }.map(\.dominantDelta)
            var pass = "\(label) clear: no sustained band Δ < −6 dB"
            if !deltas.isEmpty {
                let best = percentile(deltas, 0.05)
                if best.isFinite { pass += String(format: " (min dominant-band Δ %.1f dB)", best) }
            }
            if restSlice.peak <= 1e-6 { pass += " (foreground alone)" }
            result.passes.append(pass)
        }
        let analysis = Masking(target: target, rest: rest, window: window, context: context)
        for run in masked.prefix(2) {
            result.findings.append(analysis.finding(for: fg.id, label: label, metrics: metrics[run]))
        }
        return result
    }

    private static func missingForeground(_ id: String, context: Context) -> String {
        if let first = context.diagnostics.first(where: { $0.id == id }) {
            if first.muted { return "clip is muted" }
            if first.intensityExcluded { return "clip is excluded by sound intensity" }
            return "clip has no playable audio"
        }
        return context.missing.contains(id) ? "source file missing" : "no clip with id '\(id)'"
    }

    private struct FrameMetric {
        var share = 0.0
        var dominantDelta = 0.0
        var bands: [Int] = []
        var masked: Bool { share >= 0.5 }

        init(target: [Double], rest: [Double]) {
            let epsilon = 1e-12
            let total = target.reduce(0, +)
            guard total > 1e-9 else { return }
            var maskedEnergy = 0.0
            var dominantShare = 0.0
            var deltaSum = 0.0
            for b in target.indices {
                let fraction = target[b] / total
                guard fraction >= 0.15 else { continue }
                let delta = 10 * log10((target[b] + epsilon) / (rest[b] + epsilon))
                dominantShare += fraction
                deltaSum += delta * fraction
                if delta < -6 {
                    maskedEnergy += target[b]
                    bands.append(b)
                }
            }
            if dominantShare > 0 {
                share = maskedEnergy / total
                dominantDelta = deltaSum / dominantShare
            }
        }
    }

    /// Equal counts used to fall back to dictionary iteration order, changing
    /// both the label and the estimated gain between identical reviews.
    static func dominantBands(_ counts: [Int: Int]) -> [Int] {
        counts.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.prefix(2).map(\.key)
    }

    private struct Masking {
        let target: Spectrum
        let rest: Spectrum
        let window: Window
        let context: Context

        struct Competitor {
            let id: String
            let improvement: Double
            let level: Double
        }

        func competitors(excluding id: String, run: ClosedRange<Int>, bands: [Int]) -> [Competitor] {
            let start = window.samples.lowerBound + run.lowerBound * Spectrum.hop
            let end = min(
                window.samples.upperBound, window.samples.lowerBound + run.upperBound * Spectrum.hop + Spectrum.frame)
            let range = start..<end
            var competitors: [Competitor] = []
            for track in context.tracks where track.id != id && track.range.overlaps(range) {
                let solo = context.sum(in: range) { $0.id == track.id }
                guard let spectrum = Spectrum(solo) else { continue }
                let gain = target.improvement(omitting: spectrum, from: rest, run: run, bands: bands)
                let level = rmsDB(solo)
                if gain > 0.05 || level > -100 {
                    competitors.append(Competitor(id: track.id, improvement: gain, level: level))
                }
            }
            competitors.sort {
                if abs($0.improvement - $1.improvement) > 1e-9 { return $0.improvement > $1.improvement }
                if abs($0.level - $1.level) > 1e-9 { return $0.level > $1.level }
                return $0.id < $1.id
            }
            return competitors
        }

        func finding(for id: String, label: String, metrics: ArraySlice<FrameMetric>) -> Finding {
            let run = metrics.startIndex...(metrics.endIndex - 1)
            let runStartTime = window.seconds.lowerBound + Double(run.lowerBound) * Spectrum.hopSeconds
            let runEndTime =
                window.seconds.lowerBound + Double(run.upperBound) * Spectrum.hopSeconds + Spectrum.frameSeconds
            let meanShare = metrics.reduce(0) { $0 + $1.share } / Double(metrics.count)
            let meanDelta = metrics.reduce(0) { $0 + $1.dominantDelta } / Double(metrics.count)
            let counts = metrics.reduce(into: [Int: Int]()) { counts, metric in
                for band in metric.bands { counts[band, default: 0] += 1 }
            }
            let bands = dominantBands(counts)
            let competitors = competitors(excluding: id, run: run, bands: bands)
            let culpritIDs = competitors.prefix(2).map(\.id)
            let top = competitors.first
            let bandLabel = bands.map { Spectrum.bandNames[$0] }.joined(separator: ", ")
            let duration = Spectrum.duration(of: run)
            let detail: String
            if let top, top.improvement > 0.05 {
                detail = String(
                    format: "sustained %.2fs collision in %@; omitting '%@' raises Δ by ~%.1f dB", duration, bandLabel,
                    top.id, top.improvement)
            } else {
                detail = String(
                    format: "sustained %.2fs collision in %@; no single competitor dominates the masking", duration,
                    bandLabel)
            }
            let window = runStartTime...min(runEndTime, context.duration)
            let action: String
            if let top, top.improvement > 0.05 {
                action =
                    "shift '\(top.id)' out of this window, move it to a register outside \(bandLabel), try short EQ, or duck '\(top.id)' 8–12 dB; then compare"
            } else {
                action =
                    "thin competing layers or move the foreground to a clearer register during this window; then compare"
            }
            let compare = context.comparison(window, margin: 0.25)
            return Finding(
                severity: .possible, kind: .masking,
                title: "\(label) masking risk for \(String(format: "%.2f", duration))s",
                detail: detail, window: window, culprits: culpritIDs,
                observed: String(
                    format:
                        "mean dominant-band Δ %.1f dB, masked share %.0f%% (masked bands carry ≥50%% of target energy)",
                    meanDelta, meanShare * 100),
                expected: "Δ ≥ −6 dB across bands carrying ≥50% of foreground energy",
                action: action, compare: compare, score: 70 + min(duration, 3) * 10)
        }
    }
}
