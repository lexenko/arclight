import Foundation

extension SoundArcCritic {
    static func checkTurn(_ turn: SoundArc.Turn, context: Context) -> CheckResult {
        var result = CheckResult()
        let label = "quiet.\(turn.quiet.rawValue) \(Self.label(turn.from, turn.to))"
        guard
            let window = result.window(
                from: turn.from, to: turn.to, duration: context.duration, minimum: 0.04, label: label)
        else { return result }
        let isMusic = turn.quiet == .music
        func signal(_ samples: Range<Int>) -> Stereo {
            if isMusic { return context.sum(in: samples) { $0.role == "music" } }
            return context.mix.slice(samples)
        }
        let preFrom = Int((max(0, turn.from - 1.5) * Stereo.rate).rounded())
        let pre = signal(preFrom..<window.samples.lowerBound)
        let preReference = percentile(shortBlocks(pre, offset: 0).map(\.rms), 0.75)
        let slice = signal(window.samples)
        let blocks = shortBlocks(slice, offset: Double(window.samples.lowerBound) / Stereo.rate)
        guard !blocks.isEmpty else {
            result.unavailable.append("\(label) has no measurable blocks")
            return result
        }

        let relative = preReference > -70 ? preReference - turn.depthDB : -60
        let limit = isMusic ? relative : min(-60, relative)
        let stats = QuietStats(blocks: blocks, limit: limit, isMusic: isMusic, window: window)
        // The rest of the mix may continue through a music-only withdrawal.
        var world = -120.0
        if isMusic {
            var remaining = context.mix.slice(window.samples)
            remaining.add(slice, gain: -1)
            world = rmsDB(remaining)
        }
        if stats.failed {
            result.findings.append(
                stats.finding(
                    turn: turn, window: window, label: label, preReference: preReference,
                    nonMusicInside: world, context: context))
        } else {
            var pass = String(
                format: "%@ quiet kept: inside P95 %.1f dBFS, peak %.1f dBFS, limit %.1f dBFS",
                label, stats.insideP95, stats.insidePeak, limit)
            if isMusic { pass += String(format: "; world continues at %.1f dBFS", world) }
            result.passes.append(pass)
        }
        return result
    }

    private struct QuietStats {
        let limitRMS: Double
        let insideP95: Double
        let maxBlock: Double
        let insidePeak: Double
        let failed: Bool
        private var longestQuiet = 0.0
        private var firstLeak: Double?
        private var leakedDuration = 0.0

        init(blocks: [ShortBlock], limit: Double, isMusic: Bool, window: Window) {
            let levels = blocks.map(\.rms)
            limitRMS = limit
            insideP95 = percentile(levels, 0.95)
            maxBlock = levels.max() ?? -120
            insidePeak = blocks.map(\.peak).max() ?? -120
            let hopSeconds = Double(ShortBlock.hop) / Stereo.rate
            let windowSeconds = Double(ShortBlock.frames) / Stereo.rate
            var runBlocks = 0
            var leakStart: Double?
            for block in blocks {
                if block.rms <= limit && (isMusic || block.peak <= -50) {
                    runBlocks += 1
                    longestQuiet = max(longestQuiet, Double(runBlocks - 1) * hopSeconds + windowSeconds)
                    leakStart = nil
                } else {
                    if firstLeak == nil { firstLeak = block.time - window.seconds.lowerBound }
                    if leakStart == nil { leakStart = block.time }
                    leakedDuration = max(leakedDuration, (block.time - (leakStart ?? block.time)) + windowSeconds)
                    runBlocks = 0
                }
            }
            failed =
                insideP95 > limit + 0.1 || maxBlock > limit + 3 || (!isMusic && insidePeak > -50)
                || longestQuiet < window.span - 0.05
        }

        func finding(
            turn: SoundArc.Turn, window: Window, label: String, preReference: Double,
            nonMusicInside: Double, context: Context
        ) -> Finding {
            let isMusic = turn.quiet == .music
            var culpritScored = context.contributors(in: window.samples, above: limitRMS - 6) {
                !isMusic || $0.role == "music"
            }
            if culpritScored.isEmpty {
                let matching = context.diagnostics.filter { !isMusic || $0.role == "music" }
                culpritScored = matching.prefix(4).map { ($0.id, -120) }
            }
            let culpritIDs = culpritScored.map(\.id)
            let leakMs = Int(((firstLeak ?? 0) * 1000).rounded())
            let leakAmount = max(0, maxBlock - limitRMS)
            let culpritTop = culpritScored.first
            let detail: String
            if let culpritTop {
                detail =
                    "first leak \(leakMs) ms into the turn; loudest survivor '\(culpritTop.id)' at \(Format.number(culpritTop.rms.rounded(places: 1))) dBFS (reverb/return tail)"
            } else {
                detail = "first leak \(leakMs) ms into the turn; tail above the quiet limit"
            }
            let expected: String
            if isMusic {
                expected = String(
                    format: "music group ≤ %.1f dBFS (pre-turn P75 %.1f − %.0f dB) for the whole span",
                    limitRMS, preReference, turn.depthDB)
            } else {
                expected = String(
                    format: "≤ −60 dBFS RMS and ≤ −50 dBFS peak (%.0f dB under pre-turn %.1f dBFS) for the whole span",
                    turn.depthDB, preReference)
            }
            let action: String
            if isMusic {
                action =
                    "shorten the reverb/return tail on '\(culpritTop?.id ?? "music")' so it finishes before \(Format.number(turn.from.rounded(places: 2)))s, or fade/automate it to zero through the turn"
            } else {
                action =
                    "pull every dry path and reverb return to zero by \(Format.number(turn.from.rounded(places: 2)))s; check '\(culpritTop?.id ?? "the tail")' and shorten its return or add a fade before the turn"
            }
            let compare = context.comparison(turn.from...turn.to)
            return Finding(
                severity: .violation, kind: .quiet,
                title: "\(label) leaks \(String(format: "%.0f", leakAmount)) dB over the limit",
                detail: detail, window: window.seconds, culprits: culpritIDs,
                observed: String(
                    format: "inside P95 %.1f dBFS, max block %.1f dBFS, peak %.1f dBFS, longest quiet %.2fs%@",
                    insideP95, maxBlock, insidePeak, longestQuiet,
                    isMusic ? String(format: ", world %.1f dBFS", nonMusicInside) : ""),
                expected: expected, action: action, compare: compare,
                score: 90 + min(leakAmount, 20) + (leakedDuration > 0.05 ? 2 : 0))
        }
    }

    private struct ShortBlock {
        static let frames = 480
        static let hop = 240
        let time: Double
        let rms: Double
        let peak: Double
    }

    /// Unweighted stereo RMS in 10 ms blocks with a 5 ms hop. Short pre-rolls
    /// contribute one partial block, including when the whole mix is quiet.
    private static func shortBlocks(_ s: Stereo, offset: Double) -> [ShortBlock] {
        guard s.count > 0 else { return [] }
        let window = min(s.count, ShortBlock.frames)
        return stride(from: 0, through: s.count - window, by: ShortBlock.hop).map { start in
            let range = start..<(start + window)
            var sum = 0.0, peak: Float = 0
            for i in range {
                let l = s.l[i], r = s.r[i]
                sum += Double(l) * Double(l) + Double(r) * Double(r)
                peak = max(peak, max(abs(l), abs(r)))
            }
            let mean = sum / Double(window * 2)
            let dB = mean > 1e-12 ? 10 * log10(mean) : -120
            let peakDB = peak > 1e-7 ? 20 * log10(Double(peak)) : -120
            return ShortBlock(time: offset + Double(start) / Stereo.rate, rms: dB, peak: peakDB)
        }
    }
}
