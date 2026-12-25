import Accelerate
import Foundation

/// Measures a `SoundArc` against rendered PCM: promised music presence, declared quiet/withholding
/// and sustained foreground spectral masking risk. It never edits or mutes anything.
public enum SoundArcCritic {
    public enum Severity: String, Sendable {
        case violation, possible, unknown
    }

    public enum Kind: String, Sendable {
        case music, quiet, masking
    }

    public struct Finding: Equatable, Sendable {
        public var severity: Severity
        public var kind: Kind
        public var title: String
        public var detail: String
        public var window: ClosedRange<Double>?
        public var culprits: [String]
        public var observed: String
        public var expected: String
        public var action: String
        public var compare: String?
        public var score: Double

        public var line: String {
            var text = "[\(severity.rawValue)] \(title): \(detail)"
            if let window {
                text +=
                    " (\(Format.number(window.lowerBound.rounded(places: 2)))–\(Format.number(window.upperBound.rounded(places: 2)))s)"
            }
            if !culprits.isEmpty { text += " · culprits: \(culprits.joined(separator: ", "))" }
            text += " · observed \(observed); expected \(expected)."
            if !action.isEmpty { text += " Fix: \(action)" }
            if let compare { text += " Compare \(compare)." }
            return text
        }
    }

    public struct Report: Equatable, Sendable {
        public var findings: [Finding]
        public var passes: [String]
        public var unavailable: [String]
        public var checked: Int
        public var scope: String

        public var hasViolations: Bool { findings.contains { $0.severity == .violation } }

        public var text: String {
            var lines = [
                "arc \(scope): \(checked) obligation\(checked == 1 ? "" : "s"), \(findings.count) finding\(findings.count == 1 ? "" : "s")"
            ]
            for (index, finding) in findings.enumerated() {
                lines.append("\(index + 1). \(finding.line)")
            }
            for pass in passes { lines.append("pass: " + pass) }
            for item in unavailable { lines.append("unavailable: " + item) }
            if findings.isEmpty && passes.isEmpty && unavailable.isEmpty {
                lines.append("no arc obligations to verify")
            }
            return lines.joined(separator: "\n")
        }
    }

    // MARK: - Public entry points

    public static func evaluate(
        arc: SoundArc, scene: Scene, rendered: SceneMix.Rendered, assets: URL? = nil
    ) -> Report {
        let total = max(1, Int((scene.duration * Stereo.rate).rounded()))
        var mix = rendered.mix
        if mix.count < total {
            var padded = Stereo(count: total)
            let n = min(total, mix.count)
            if n > 0 {
                padded.l.replaceSubrange(0..<n, with: mix.l[0..<n])
                padded.r.replaceSubrange(0..<n, with: mix.r[0..<n])
            }
            mix = padded
        } else if mix.count > total {
            mix = Stereo(l: Array(mix.l[0..<total]), r: Array(mix.r[0..<total]))
        }
        let mastered = SceneMix.master(mix, loudness: scene.loudness)
        var tracks: [Track] = []
        for stem in rendered.stems {
            tracks.append(
                Track(
                    id: stem.id, src: stem.ref.src, role: stem.ref.role ?? (stem.isReference ? "voice" : "sfx"),
                    isReference: stem.isReference,
                    start: stem.start, audio: stem.audio))
        }
        let context = Context(
            duration: scene.duration, mix: mastered, tracks: tracks, missing: rendered.missing,
            diagnostics: diagnostics(for: [scene]), scope: "scene", speech: rendered.speech)
        return run(arc: arc, context: context)
    }

    public static func evaluateJoined(
        arc: SoundArc, scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) throws -> Report {
        let rate = Stereo.rate
        var offsets: [Int] = []
        var frames = 0
        for count in counts {
            offsets.append(Int((Double(frames) / fps * rate).rounded()))
            frames += count
        }
        let baseTotal = Int((Double(frames) / fps * rate).rounded())
        let exported = try ProjectSound.exportMix(
            scenes: scenes, counts: counts, fps: fps, project: project, assets: assets)
        let total = max(exported?.count ?? baseTotal, baseTotal)
        let duration = Double(total) / rate
        var mix = exported ?? Stereo(count: total)
        if mix.count < total {
            var padded = Stereo(count: total)
            padded.l.replaceSubrange(0..<mix.count, with: mix.l)
            padded.r.replaceSubrange(0..<mix.count, with: mix.r)
            mix = padded
        }
        var tracks: [Track] = []
        var missing: [String] = []
        var allDiagnostics: [RefDiagnostic] = []
        for (index, scene) in scenes.enumerated() where index < offsets.count {
            let rendered = SceneMix.render(scene, assets: assets)
            missing += rendered.missing
            allDiagnostics += diagnostics(for: [scene])
            for stem in rendered.stems {
                tracks.append(
                    Track(
                        id: stem.id, src: stem.ref.src, role: stem.ref.role ?? (stem.isReference ? "voice" : "sfx"),
                        isReference: stem.isReference,
                        start: offsets[index] + stem.start, audio: stem.audio))
            }
        }
        let plan = ProjectSound.plan(project)
        for ref in plan.soundtrack {
            let url = SceneAudio.url(ref, assets: assets)
            guard let file = try? Stereo.read(url), file.count > 0 else {
                missing.append(ref.src)
                continue
            }
            var adjusted = ref
            if adjusted.gain == nil { adjusted.gain = ProjectSound.roleGain(adjusted.role) }
            guard let stem = SceneMix.stem(adjusted, file: file, duration: duration) else { continue }
            tracks.append(
                Track(
                    id: stem.id, src: ref.src, role: ref.role, isReference: false, start: stem.start,
                    audio: stem.audio))
        }
        // Project soundtrack clips are not part of scene diagnostics; report their mute state too.
        for ref in (project.soundtrack ?? []) where ref.mute == true {
            allDiagnostics.append(
                RefDiagnostic(
                    id: ref.id ?? ref.src, src: ref.src, role: ref.role, muted: true, intensityExcluded: false,
                    scene: "project"))
        }
        let context = Context(
            duration: duration, mix: mix, tracks: tracks, missing: missing, diagnostics: allDiagnostics,
            scope: "joined", speech: [])
        return run(arc: arc, context: context)
    }

    // MARK: - Shared model

    private struct Track: Sendable {
        let id: String
        let src: String
        let role: String?
        let isReference: Bool
        let start: Int
        let audio: Stereo

        var range: Range<Int> { start..<(start + audio.count) }
    }

    private struct RefDiagnostic: Sendable {
        let id: String
        let src: String
        let role: String?
        let muted: Bool
        let intensityExcluded: Bool
        let scene: String
    }

    private struct Context: Sendable {
        let duration: Double
        let mix: Stereo
        let tracks: [Track]
        let missing: [String]
        let diagnostics: [RefDiagnostic]
        let scope: String
        let speech: [ClosedRange<Double>]
    }

    private static func diagnostics(for scenes: [Scene]) -> [RefDiagnostic] {
        var out: [RefDiagnostic] = []
        for scene in scenes {
            if let ref = scene.audio {
                out.append(
                    RefDiagnostic(
                        id: "audio", src: ref.src, role: ref.role ?? "voice",
                        muted: ref.mute == true || scene.isStemMuted(for: ref, isReference: true),
                        intensityExcluded: false, scene: scene.id))
            }
            for ref in scene.sounds ?? [] {
                let excluded = !scene.includesSound(ref)
                out.append(
                    RefDiagnostic(
                        id: ref.id ?? ref.src, src: ref.src, role: ref.role ?? "sfx",
                        muted: ref.mute == true || scene.isStemMuted(for: ref, isReference: false),
                        intensityExcluded: excluded, scene: scene.id))
            }
        }
        return out
    }

    private static func run(arc: SoundArc, context: Context) -> Report {
        var findings: [Finding] = []
        var passes: [String] = []
        var unavailable: [String] = []
        var checked = 0
        if let music = arc.music, music == "none" {
            passes.append("arc opts out of added music (music:\"none\"); no score warning forced")
        }
        let requirements = arc.effectiveRequirements(sceneDuration: context.duration)
        for req in requirements {
            checked += 1
            let result = checkRequired(req, context: context)
            findings += result.findings
            passes += result.passes
            unavailable += result.unavailable
        }
        for turn in arc.turns {
            checked += 1
            let result = checkTurn(turn, context: context)
            findings += result.findings
            passes += result.passes
            unavailable += result.unavailable
        }
        for foreground in arc.foreground {
            checked += 1
            let result = checkForeground(foreground, context: context)
            findings += result.findings
            passes += result.passes
            unavailable += result.unavailable
        }
        if !arc.motifs.isEmpty {
            unavailable.append(
                "\(arc.motifs.count) motif declaration(s) are stored but motif similarity is not measured")
        }
        // Rank violations before possibilities/unknowns, then by importance score; cap at three.
        let order: [Severity: Int] = [.violation: 0, .possible: 1, .unknown: 2]
        findings.sort {
            let a = order[$0.severity] ?? 3, b = order[$1.severity] ?? 3
            if a != b { return a < b }
            if abs($0.score - $1.score) > 1e-9 { return $0.score > $1.score }
            return $0.title < $1.title
        }
        if findings.count > 3 { findings = Array(findings.prefix(3)) }
        return Report(
            findings: findings, passes: passes, unavailable: unavailable, checked: checked, scope: context.scope)
    }

    // MARK: - PCM helpers

    private static func slice(_ s: Stereo, from: Int, to: Int) -> Stereo {
        let a = max(0, min(s.count, from)), b = max(a, min(s.count, to))
        guard b > a else { return Stereo(count: 0) }
        return Stereo(l: Array(s.l[a..<b]), r: Array(s.r[a..<b]))
    }

    private static func sumTracks(
        _ tracks: [Track], predicate: (Track) -> Bool, from: Int, to: Int
    ) -> Stereo {
        let a = max(0, from), b = max(a, to)
        var out = Stereo(count: b - a)
        guard b > a else { return out }
        for track in tracks where predicate(track) {
            let start = max(a, track.start), end = min(b, track.start + track.audio.count)
            guard end > start else { continue }
            for i in start..<end {
                let ti = i - track.start, oi = i - a
                out.l[oi] += track.audio.l[ti]
                out.r[oi] += track.audio.r[ti]
            }
        }
        return out
    }

    private static func rmsDB(_ s: Stereo, range: Range<Int>? = nil) -> Double {
        let r = (range ?? 0..<s.count).clamped(to: 0..<s.count)
        guard !r.isEmpty else { return -120 }
        var sum = 0.0
        for i in r {
            let l = Double(s.l[i]), rr = Double(s.r[i])
            sum += l * l + rr * rr
        }
        let mean = sum / Double(r.count * 2)
        return mean > 1e-12 ? 10 * log10(mean) : -120
    }

    private static func rmsDB(_ samplesL: [Float], _ samplesR: [Float]) -> Double {
        rmsDB(Stereo(l: samplesL, r: samplesR))
    }

    private static func peakDB(_ s: Stereo) -> Double {
        let p = s.peak
        return p > 1e-7 ? 20 * log10(Double(p)) : -120
    }

    private static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return -120 }
        let sorted = values.sorted()
        let idx = min(max(0, p), 1) * Double(sorted.count - 1)
        let low = Int(floor(idx)), high = Int(ceil(idx))
        let fraction = idx - Double(low)
        return sorted[low] + (sorted[high] - sorted[low]) * fraction
    }

    private struct ShortBlock {
        var time: Double
        var rms: Double
        var peak: Double
    }

    /// 10 ms unweighted stereo RMS blocks at 5 ms hop, wholly inside the slice.
    private static func shortBlocks(_ s: Stereo, offset: Double, window: Int = 480, hop: Int = 240) -> [ShortBlock] {
        guard s.count >= window else {
            guard s.count > 0 else { return [] }
            return [ShortBlock(time: offset, rms: rmsDB(s), peak: peakDB(s))]
        }
        var out: [ShortBlock] = []
        var start = 0
        while start + window <= s.count {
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
            out.append(ShortBlock(time: offset + Double(start) / Stereo.rate, rms: dB, peak: peakDB))
            start += hop
        }
        return out
    }

    // MARK: - Required music

    private struct CheckResult {
        var findings: [Finding] = []
        var passes: [String] = []
        var unavailable: [String] = []
    }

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
        let loSample = Int((lo * Stereo.rate).rounded()), hiSample = Int((hi * Stereo.rate).rounded())
        let tracks = context.tracks.filter { ($0.role ?? "") == role }
        let overlapping = tracks.filter {
            $0.range.overlaps(loSample..<hiSample) && $0.start < hiSample && $0.range.upperBound > loSample
        }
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

    private static func checkRequired(_ req: SoundArc.Required, context: Context) -> CheckResult {
        var result = CheckResult()
        let lo = max(0, req.from), hi = min(context.duration, req.to)
        let label =
            "\(req.role) \(Format.number(req.from.rounded(places: 2)))–\(Format.number(req.to.rounded(places: 2)))s"
        guard hi - lo > 0.05 else {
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
                "required \(req.role) window ends after the timeline; measured only \(Format.number(lo))–\(Format.number(hi))s"
            )
        }
        let loSample = Int((lo * Stereo.rate).rounded())
        let hiSample = Int((hi * Stereo.rate).rounded())
        let group = sumTracks(
            context.tracks, predicate: { ($0.role ?? "") == req.role }, from: loSample, to: hiSample)
        let span = hi - lo
        let diagnosis = diagnose(role: req.role, lo: lo, hi: hi, context: context)
        guard group.count > 0, group.peak > 1e-6 else {
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music,
                    title:
                        "required \(req.role) missing at \(Format.number(lo.rounded(places: 2)))–\(Format.number(hi.rounded(places: 2)))s",
                    detail: diagnosis.cause, window: lo...hi, culprits: diagnosis.culprits,
                    observed: "no audible \(req.role) PCM",
                    expected: "≥ \(Int((req.minActive * 100).rounded()))% active windows",
                    action: diagnosis.action,
                    compare:
                        "\(Format.number(max(0, lo - 0.5).rounded(places: 2)))–\(Format.number(min(context.duration, hi + 0.5).rounded(places: 2)))s",
                    score: 100))
            return result
        }
        let k = Loudness.kWeighted(group)
        let window = min(group.count, Int(0.1 * Stereo.rate))
        let hop = max(1, Int(0.02 * Stereo.rate))
        var levels: [Double] = []
        if group.count <= window {
            levels.append(Loudness.level(k))
        } else {
            var start = 0
            while start + window <= group.count {
                levels.append(Loudness.level(k, start..<(start + window)))
                start += hop
            }
        }
        let aboveFloor = levels.filter { $0 > -55 }
        guard !aboveFloor.isEmpty else {
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music,
                    title:
                        "required \(req.role) silent at \(Format.number(lo.rounded(places: 2)))–\(Format.number(hi.rounded(places: 2)))s",
                    detail: diagnosis.cause
                        + " (peak \(Format.number(percentile(levels, 1).isFinite ? percentile(levels, 1) : -120)) LUFS)",
                    window: lo...hi, culprits: diagnosis.culprits,
                    observed: "all windows below −55 LUFS",
                    expected: "≥ \(Int((req.minActive * 100).rounded()))% active windows",
                    action: diagnosis.action,
                    compare:
                        "\(Format.number(max(0, lo - 0.5).rounded(places: 2)))–\(Format.number(min(context.duration, hi + 0.5).rounded(places: 2)))s",
                    score: 100))
            return result
        }
        let p95 = percentile(aboveFloor, 0.95)
        let gate = max(-55, p95 - 30)
        var activeFlags: [Bool] = []
        for level in levels where level > -55 {
            activeFlags.append(level >= gate)
        }
        // Recount all windows so quiet authored rests count against the active ratio.
        activeFlags = levels.map { $0 > -55 && $0 >= gate }
        let activeCount = activeFlags.filter { $0 }.count
        let activeRatio = levels.isEmpty ? 0 : Double(activeCount) / Double(levels.count)
        // Count contiguous active clusters and their sounding span.
        var clusters: [(start: Int, end: Int)] = []
        for (index, active) in activeFlags.enumerated() where active {
            if let last = clusters.last, index <= last.end + 2 {
                clusters[clusters.count - 1].end = index
            } else {
                clusters.append((index, index))
            }
        }
        let hopSeconds = Double(hop) / Stereo.rate
        let windowSeconds = Double(window) / Stereo.rate
        let activeTime = clusters.reduce(0.0) { sum, cluster in
            let covers = Double(cluster.end - cluster.start) * hopSeconds + windowSeconds
            return sum + min(covers, span)
        }
        let briefLimit = min(0.35, span * 0.5)
        let brief = activeCount <= 5 || (clusters.count <= 1 && activeTime < briefLimit - 1e-6)
        if brief {
            let contributor = topTracks(
                in: loSample..<hiSample, predicate: { ($0.role ?? "") == req.role }, context: context)
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music,
                    title:
                        "required \(req.role) is only a brief click at \(Format.number(lo.rounded(places: 2)))–\(Format.number(hi.rounded(places: 2)))s",
                    detail: "a single short attack is not a sustained \(req.role) cue",
                    window: lo...hi, culprits: contributor.ids,
                    observed:
                        "\(activeCount) active 100 ms windows (~\(Format.number(activeTime.rounded(places: 2)))s sounding)",
                    expected: "≥ \(Int((req.minActive * 100).rounded()))% active windows across the span",
                    action:
                        "add sustained developing voices across the window or move the accent out of the music role; check the whole window with picture",
                    compare:
                        "\(Format.number(max(0, lo - 0.5).rounded(places: 2)))–\(Format.number(min(context.duration, hi + 0.5).rounded(places: 2)))s",
                    score: 95))
            return result
        }
        if activeRatio + 0.0001 < req.minActive {
            let contributor = topTracks(
                in: loSample..<hiSample, predicate: { ($0.role ?? "") == req.role }, context: context)
            let cause =
                contributor.ids.isEmpty
                ? diagnosis.cause
                : "\(req.role) is present only part of the window (\(contributor.ids.joined(separator: ", ")))"
            result.findings.append(
                Finding(
                    severity: .violation, kind: .music,
                    title:
                        "required \(req.role) too sparse at \(Format.number(lo.rounded(places: 2)))–\(Format.number(hi.rounded(places: 2)))s",
                    detail: cause, window: lo...hi,
                    culprits: contributor.ids.isEmpty ? diagnosis.culprits : contributor.ids,
                    observed: String(
                        format: "%.0f%% active (%d/%d windows), P95 %.1f LUFS", activeRatio * 100, activeCount,
                        levels.count, p95),
                    expected: "≥ \(Int((req.minActive * 100).rounded()))% active windows",
                    action:
                        "extend or sustain the \(req.role) cue across the quiet part of the window; keep any intended rest honest",
                    compare:
                        "\(Format.number(max(0, lo - 0.5).rounded(places: 2)))–\(Format.number(min(context.duration, hi + 0.5).rounded(places: 2)))s",
                    score: 90 + (req.minActive - activeRatio) * 10))
            return result
        }
        let contributors = topTracks(
            in: loSample..<hiSample, predicate: { ($0.role ?? "") == req.role }, context: context)
        result.passes.append(
            String(
                format: "%@ present %@–%@s: %.0f%% active, P95 %.1f LUFS, %d clip(s)%@",
                req.role, Format.number(lo.rounded(places: 2)), Format.number(hi.rounded(places: 2)), activeRatio * 100,
                p95, contributors.ids.count,
                contributors.ids.isEmpty ? "" : " [\(contributors.ids.joined(separator: ", "))]"))
        return result
    }

    private static func topTracks(
        in range: Range<Int>, predicate: (Track) -> Bool, context: Context, limit: Int = 4
    ) -> (ids: [String], levels: [Double]) {
        var scored: [(id: String, rms: Double)] = []
        for track in context.tracks where predicate(track) && track.range.overlaps(range) {
            let start = max(range.lowerBound, track.start)
            let end = min(range.upperBound, track.start + track.audio.count)
            guard end > start else { continue }
            let local = (start - track.start)..<(end - track.start)
            let level = rmsDB(track.audio, range: local)
            if level > -100 { scored.append((track.id, level)) }
        }
        scored.sort {
            if abs($0.rms - $1.rms) > 1e-9 { return $0.rms > $1.rms }
            return $0.id < $1.id
        }
        let picked = Array(scored.prefix(limit))
        return (picked.map(\.id), picked.map(\.rms))
    }

    // MARK: - Withholding / quiet

    private static func checkTurn(_ turn: SoundArc.Turn, context: Context) -> CheckResult {
        var result = CheckResult()
        let lo = max(0, turn.from), hi = min(context.duration, turn.to)
        let label =
            "quiet.\(turn.quiet.rawValue) \(Format.number(turn.from.rounded(places: 2)))–\(Format.number(turn.to.rounded(places: 2)))s"
        guard hi - lo > 0.04 else {
            result.unavailable.append("\(label) is outside or too short on the timeline")
            return result
        }
        if turn.to > context.duration + 0.05 {
            result.unavailable.append(
                "\(label) ends after the timeline; measured only \(Format.number(lo))–\(Format.number(hi))s")
        }
        let rate = Stereo.rate
        let preStart = max(0, turn.from - 1.5)
        let preFrom = Int((preStart * rate).rounded()), preTo = Int((turn.from * rate).rounded())
        let turnFrom = Int((lo * rate).rounded()), turnTo = Int((hi * rate).rounded())
        let isMusic = turn.quiet == .music
        let predicate: (Track) -> Bool = { track in
            isMusic ? (track.role ?? "") == "music" : true
        }
        let preSlice: Stereo
        let turnSlice: Stereo
        if isMusic {
            preSlice = sumTracks(context.tracks, predicate: predicate, from: preFrom, to: preTo)
            turnSlice = sumTracks(context.tracks, predicate: predicate, from: turnFrom, to: turnTo)
        } else {
            preSlice = slice(context.mix, from: preFrom, to: preTo)
            turnSlice = slice(context.mix, from: turnFrom, to: turnTo)
        }
        let preBlocks = shortBlocks(preSlice, offset: Double(preFrom) / rate)
        let preReference = percentile(preBlocks.map(\.rms), 0.75)
        let blocks = shortBlocks(turnSlice, offset: Double(turnFrom) / rate)
        guard !blocks.isEmpty else {
            result.unavailable.append("\(label) has no measurable blocks")
            return result
        }
        let limitRMS: Double
        if isMusic {
            limitRMS = preReference > -70 ? preReference - turn.depthDB : -60
        } else {
            limitRMS = preReference > -70 ? min(-60, preReference - turn.depthDB) : -60
        }
        let peakLimit = isMusic ? limitRMS + 24 : -50.0
        let insideP95 = percentile(blocks.map(\.rms), 0.95)
        let maxBlock = blocks.map(\.rms).max() ?? -120
        let insidePeak = blocks.map(\.peak).max() ?? -120
        // Longest contiguous quiet run measured from the block grid.
        let hopSeconds = 240.0 / rate, windowSeconds = 480.0 / rate
        var longestQuiet = 0.0, runBlocks = 0
        var firstLeak: Double?
        var leakedDuration = 0.0
        var leakRunStart: Double?
        for block in blocks {
            // A block is quiet only when its RMS is at or under the limit; peak is checked separately for all.
            let blockQuiet = block.rms <= limitRMS && (!isMusic ? block.peak <= peakLimit : true)
            if blockQuiet {
                runBlocks += 1
                longestQuiet = max(longestQuiet, Double(runBlocks - 1) * hopSeconds + windowSeconds)
                if leakRunStart != nil { leakRunStart = nil }
            } else {
                if firstLeak == nil { firstLeak = block.time - lo }
                if leakRunStart == nil { leakRunStart = block.time }
                leakedDuration = max(leakedDuration, (block.time - (leakRunStart ?? block.time)) + windowSeconds)
                runBlocks = 0
            }
        }
        let span = hi - lo
        let failed =
            insideP95 > limitRMS + 0.1 || maxBlock > limitRMS + 3.0 || (!isMusic && insidePeak > peakLimit)
            || longestQuiet < span - 0.05
        // Surviving world level (helpful for score withdrawal).
        let nonMusicInside: Double
        if isMusic {
            let allInside = slice(context.mix, from: turnFrom, to: turnTo)
            let musicInside = turnSlice
            let world = subtract(allInside, musicInside)
            nonMusicInside = rmsDB(world)
        } else {
            nonMusicInside = -120
        }
        guard failed else {
            var pass = String(
                format: "%@ quiet kept: inside P95 %.1f dBFS, peak %.1f dBFS, limit %.1f dBFS",
                label, insideP95, insidePeak, limitRMS)
            if isMusic {
                pass += String(format: "; world continues at %.1f dBFS", nonMusicInside)
            }
            result.passes.append(pass)
            return result
        }
        // Identify culprits overlapping the turn.
        var culpritScored: [(id: String, rms: Double, role: String?)] = []
        for track in context.tracks where predicate(track) && track.range.overlaps(turnFrom..<turnTo) {
            let start = max(turnFrom, track.start)
            let end = min(turnTo, track.start + track.audio.count)
            guard end > start else { continue }
            let local = (start - track.start)..<(end - track.start)
            let level = rmsDB(track.audio, range: local)
            if level > limitRMS - 6 { culpritScored.append((track.id, level, track.role)) }
        }
        culpritScored.sort {
            if abs($0.rms - $1.rms) > 1e-9 { return $0.rms > $1.rms }
            return $0.id < $1.id
        }
        if culpritScored.isEmpty {
            // Could be a buried mature file / missing detail; list any matching diagnostics.
            let diag = context.diagnostics.filter { isMusic ? ($0.role ?? "") == "music" : true }
            culpritScored = diag.prefix(4).map { ($0.id, -120, $0.role) }
        }
        let culpritIDs = culpritScored.prefix(4).map(\.id)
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
        let compare =
            "\(Format.number(max(0, turn.from - 0.5).rounded(places: 2)))–\(Format.number(min(context.duration, turn.to + 0.5).rounded(places: 2)))s"
        result.findings.append(
            Finding(
                severity: .violation, kind: .quiet,
                title: "\(label) leaks \(String(format: "%.0f", leakAmount)) dB over the limit",
                detail: detail, window: lo...hi, culprits: culpritIDs,
                observed: String(
                    format: "inside P95 %.1f dBFS, max block %.1f dBFS, peak %.1f dBFS, longest quiet %.2fs%@",
                    insideP95, maxBlock, insidePeak, longestQuiet,
                    isMusic ? String(format: ", world %.1f dBFS", nonMusicInside) : ""),
                expected: expected, action: action, compare: compare,
                score: 90 + min(leakAmount, 20) + (leakedDuration > 0.05 ? 2 : 0)))
        return result
    }

    private static func subtract(_ all: Stereo, _ part: Stereo) -> Stereo {
        let n = max(all.count, part.count)
        var out = Stereo(count: n)
        for i in 0..<n {
            let al = i < all.count ? all.l[i] : 0, ar = i < all.count ? all.r[i] : 0
            let pl = i < part.count ? part.l[i] : 0, pr = i < part.count ? part.r[i] : 0
            out.l[i] = al - pl
            out.r[i] = ar - pr
        }
        return out
    }

    // MARK: - Foreground spectral masking risk

    private static let bandEdges: [Double] = [80, 250, 2000, 5000, 10000]
    private static let bandNames = ["sub <80", "bass 80–250", "mid 250–2k", "presence 2–5k", "high 5–10k", "air >10k"]

    private struct Spectrum {
        let frame: Int
        let hop: Int
        let bandPowers: [[Double]]
        let times: [Double]
    }

    private static func spectrum(_ s: Stereo, frame: Int = 2048, hop: Int = 480) -> Spectrum? {
        let totalFrames = s.count <= frame ? 1 : (s.count - frame) / hop + 1
        guard totalFrames > 0 else { return nil }
        guard
            let dft = try? vDSP.DiscreteFourierTransform(
                previous: nil, count: frame, direction: .forward, transformType: .complexComplex, ofType: Float.self)
        else { return nil }
        let window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: frame)
        let hz = Stereo.rate / Double(frame)
        var powers: [[Double]] = []
        var times: [Double] = []
        powers.reserveCapacity(totalFrames)
        times.reserveCapacity(totalFrames)
        var bands = [Double](repeating: 0, count: bandEdges.count + 1)
        for f in 0..<totalFrames {
            let start = f * hop
            var left = [Float](repeating: 0, count: frame)
            var right = [Float](repeating: 0, count: frame)
            let n = min(frame, s.count - start)
            if n > 0 {
                for i in 0..<n {
                    left[i] = s.l[start + i]
                    right[i] = s.r[start + i]
                }
            }
            for b in bands.indices { bands[b] = 0 }
            for channel in [left, right] {
                var re = [Float](repeating: 0, count: frame)
                var im = [Float](repeating: 0, count: frame)
                dft.transform(
                    inputReal: vDSP.multiply(channel, window), inputImaginary: zeros, outputReal: &re,
                    outputImaginary: &im)
                for bin in 1..<(frame / 2) {
                    let hzBin = Double(bin) * hz
                    let band = bandEdges.firstIndex { hzBin < $0 } ?? bandEdges.count
                    bands[band] += Double(re[bin] * re[bin] + im[bin] * im[bin])
                }
            }
            powers.append(bands)
            times.append(Double(start) / Stereo.rate)
        }
        return Spectrum(frame: frame, hop: hop, bandPowers: powers, times: times)
    }

    private static func checkForeground(_ fg: SoundArc.Foreground, context: Context) -> CheckResult {
        var result = CheckResult()
        let label =
            "foreground '\(fg.id)' \(Format.number(fg.from.rounded(places: 2)))–\(Format.number(fg.to.rounded(places: 2)))s"
        let matches = context.tracks.filter { $0.id == fg.id }
        guard !matches.isEmpty else {
            let diag = context.diagnostics.filter { $0.id == fg.id }
            let cause: String
            if let first = diag.first {
                if first.muted {
                    cause = "clip is muted"
                } else if first.intensityExcluded {
                    cause = "clip is excluded by sound intensity"
                } else {
                    cause = "clip has no playable audio"
                }
            } else if context.missing.contains(fg.id) {
                cause = "source file missing"
            } else {
                cause = "no clip with id '\(fg.id)'"
            }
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
        let lo = max(0, fg.from), hi = min(context.duration, fg.to)
        let loSample = Int((lo * Stereo.rate).rounded()), hiSample = Int((hi * Stereo.rate).rounded())
        guard hi - lo > 0.02, hiSample > loSample else {
            result.unavailable.append("\(label) is outside or too short on the timeline")
            return result
        }
        if fg.to > context.duration + 0.05 {
            result.unavailable.append(
                "\(label) ends after the timeline; measured only \(Format.number(lo))–\(Format.number(hi))s")
        }
        let targetSlice = sumTracks(context.tracks, predicate: { $0.id == fg.id }, from: loSample, to: hiSample)
        guard targetSlice.count > 0, targetSlice.peak > 1e-5, rmsDB(targetSlice) > -90 else {
            result.findings.append(
                Finding(
                    severity: .unknown, kind: .masking, title: "\(label) is silent",
                    detail: "target has no measurable energy in the window; masking would not be evidence",
                    window: lo...hi, culprits: [fg.id], observed: "silent target",
                    expected: "audible foreground energy",
                    action:
                        "move the foreground into the window or raise it before judging masking; no gain vote from a silent target",
                    compare: nil, score: 10))
            result.unavailable.append("\(label): target is silent in this window")
            return result
        }
        let restSlice = sumTracks(context.tracks, predicate: { $0.id != fg.id }, from: loSample, to: hiSample)
        guard let targetSpec = spectrum(targetSlice), let restSpec = spectrum(restSlice),
            targetSpec.bandPowers.count == restSpec.bandPowers.count
        else {
            result.unavailable.append("\(label): spectral transform unavailable")
            return result
        }
        let frameSeconds = Double(targetSpec.frame) / Stereo.rate
        let hopSeconds = Double(targetSpec.hop) / Stereo.rate
        let epsilon = 1e-12
        struct FrameMetric {
            var masked: Bool
            var share: Double
            var dominantDelta: Double
            var bands: [Int]
        }
        var metrics: [FrameMetric] = []
        metrics.reserveCapacity(targetSpec.bandPowers.count)
        for f in 0..<targetSpec.bandPowers.count {
            let targetBands = targetSpec.bandPowers[f]
            let restBands = restSpec.bandPowers[f]
            let total = targetBands.reduce(0, +)
            guard total > 1e-9 else {
                metrics.append(FrameMetric(masked: false, share: 0, dominantDelta: 0, bands: []))
                continue
            }
            var maskedEnergy = 0.0
            var dominantShareSum = 0.0
            var deltaSum = 0.0
            var maskedBands: [Int] = []
            for b in targetBands.indices {
                let share = targetBands[b] / total
                guard share >= 0.15 else { continue }
                let delta = 10 * log10((targetBands[b] + epsilon) / (restBands[b] + epsilon))
                dominantShareSum += share
                deltaSum += delta * share
                if delta < -6.0 {
                    maskedEnergy += targetBands[b]
                    maskedBands.append(b)
                }
            }
            let share = dominantShareSum > 0 ? maskedEnergy / total : 0
            let meanDelta = dominantShareSum > 0 ? deltaSum / dominantShareSum : 0
            metrics.append(
                FrameMetric(masked: share >= 0.5, share: share, dominantDelta: meanDelta, bands: maskedBands))
        }
        // Sustained masked runs ≥ 150 ms.
        var runs: [(start: Int, end: Int)] = []
        for (index, metric) in metrics.enumerated() where metric.masked {
            if let last = runs.last, index == last.end + 1 {
                runs[runs.count - 1].end = index
            } else {
                runs.append((index, index))
            }
        }
        let durationOfRun: (Int, Int) -> Double = { start, end in
            Double(end - start) * hopSeconds + frameSeconds
        }
        var maskedRuns = runs.filter { durationOfRun($0.start, $0.end) >= 0.15 - 1e-6 }
        guard !maskedRuns.isEmpty else {
            let dominantDeltas = metrics.filter { $0.share > 0 && $0.masked == false }.map(\.dominantDelta)
            let best = dominantDeltas.isEmpty ? Double.nan : percentile(dominantDeltas, 0.05)
            var pass = "\(label) clear: no sustained band Δ < −6 dB"
            if best.isFinite { pass += String(format: " (min dominant-band Δ %.1f dB)", best) }
            if restSlice.peak <= 1e-6 { pass += " (foreground alone)" }
            result.passes.append(pass)
            return result
        }
        // Rank runs by duration and keep at most two masking findings per foreground.
        maskedRuns.sort {
            let a = durationOfRun($0.start, $0.end), b = durationOfRun($1.start, $1.end)
            return abs(a - b) > 1e-9 ? a > b : $0.start < $1.start
        }
        for run in maskedRuns.prefix(2) {
            let runStartTime = lo + Double(run.start) * hopSeconds
            let runEndTime = lo + Double(run.end) * hopSeconds + frameSeconds
            let runMetrics = Array(metrics[run.start...run.end])
            let meanShare = runMetrics.map(\.share).reduce(0, +) / Double(runMetrics.count)
            let meanDelta = runMetrics.map(\.dominantDelta).reduce(0, +) / Double(runMetrics.count)
            let bandCounts = runMetrics.flatMap(\.bands).reduce(into: [Int: Int]()) { counts, band in
                counts[band, default: 0] += 1
            }
            let dominantBands = bandCounts.sorted { $0.value > $1.value }.prefix(2).map(\.key)
            // Competitor ranking by estimated Δ improvement on omission in the masked bands.
            let runFrom = loSample + Int((Double(run.start) * Double(targetSpec.hop)).rounded())
            let runTo = min(
                hiSample,
                loSample + Int(((Double(run.end) * Double(targetSpec.hop)) + Double(targetSpec.frame)).rounded()))
            struct Competitor {
                var id: String
                var improvement: Double
                var level: Double
            }
            var competitors: [Competitor] = []
            for track in context.tracks where track.id != fg.id && track.range.overlaps(runFrom..<runTo) {
                let solo = sumTracks(context.tracks, predicate: { $0.id == track.id }, from: runFrom, to: runTo)
                guard let spec = spectrum(solo) else { continue }
                // Match frame count with run metrics by using the track spectrum over the run.
                var improvement = 0.0
                var weight = 0.0
                var targetSum = [Double](repeating: 0, count: bandEdges.count + 1)
                var restSum = [Double](repeating: 0, count: bandEdges.count + 1)
                var compSum = [Double](repeating: 0, count: bandEdges.count + 1)
                let frames = min(spec.bandPowers.count, runMetrics.count)
                guard frames > 0 else { continue }
                for f in 0..<frames {
                    let targetBands = targetSpec.bandPowers[min(run.start + f, targetSpec.bandPowers.count - 1)]
                    let restBands = restSpec.bandPowers[min(run.start + f, restSpec.bandPowers.count - 1)]
                    for b in dominantBands {
                        if b < targetBands.count {
                            targetSum[b] += targetBands[b]
                            restSum[b] += restBands[b]
                            compSum[b] += spec.bandPowers[f][b]
                        }
                    }
                }
                for b in dominantBands {
                    let current = 10 * log10((targetSum[b] + epsilon) / (restSum[b] + epsilon))
                    let remaining = max(restSum[b] - compSum[b], 0) + epsilon
                    let omitted = 10 * log10((targetSum[b] + epsilon) / remaining)
                    let w = targetSum[b]
                    improvement += (omitted - current) * w
                    weight += w
                }
                let gain = weight > 0 ? improvement / weight : 0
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
            let culpritIDs = competitors.prefix(2).map(\.id)
            let top = competitors.first
            let bandLabel = dominantBands.map { $0 < bandNames.count ? bandNames[$0] : "band \($0)" }.joined(
                separator: ", ")
            let duration = durationOfRun(run.start, run.end)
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
            let compare =
                "\(Format.number(max(0, window.lowerBound - 0.25).rounded(places: 2)))–\(Format.number(min(context.duration, window.upperBound + 0.25).rounded(places: 2)))s"
            result.findings.append(
                Finding(
                    severity: .possible, kind: .masking,
                    title: "\(label) masking risk for \(String(format: "%.2f", duration))s",
                    detail: detail, window: window, culprits: culpritIDs,
                    observed: String(
                        format:
                            "mean dominant-band Δ %.1f dB, masked share %.0f%% (masked bands carry ≥50%% of target energy)",
                        meanDelta, meanShare * 100),
                    expected: "Δ ≥ −6 dB across bands carrying ≥50% of foreground energy",
                    action: action, compare: compare, score: 70 + min(duration, 3) * 10))
        }
        return result
    }
}
