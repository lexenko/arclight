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
        let mastered = SceneMix.master(rendered.mix.resized(to: total), loudness: scene.loudness)
        let context = Context(
            duration: scene.duration, mix: mastered, tracks: rendered.stems.map { Track($0) },
            missing: rendered.missing, diagnostics: scene.audioDiagnostics, scope: "scene")
        return run(arc: arc, context: context)
    }

    public static func evaluateJoined(
        arc: SoundArc, scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) throws -> Report {
        try joinedAnalysis(
            arc: arc, scenes: scenes, counts: counts, fps: fps, project: project, assets: assets
        ).report
    }

    /// Measurement and critique must refer to the same export, including its
    /// tail and legacy frame padding. Keep nil distinct from a silent buffer.
    package static func joinedAnalysis(
        arc: SoundArc, scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) throws -> (mix: Stereo?, report: Report) {
        let timeline = try ProjectSound.SampleTimeline(counts: counts, fps: fps)
        let exported = try ProjectSound.exportMix(
            scenes: scenes, counts: counts, fps: fps, project: project, assets: assets)
        let total = max(exported?.count ?? 0, timeline.count)
        let duration = Double(total) / Stereo.rate
        let mix = exported?.resized(to: total) ?? Stereo(count: total)
        var tracks: [Track] = []
        var missing: [String] = []
        var diagnostics: [Scene.AudioDiagnostic] = []
        for (offset, scene) in zip(timeline.offsets, scenes) {
            let rendered = SceneMix.render(scene, assets: assets)
            missing += rendered.missing
            diagnostics += scene.audioDiagnostics
            tracks += rendered.stems.map { Track($0, offset: offset) }
        }
        for ref in ProjectSound.plan(project).soundtrack {
            let url = SceneAudio.url(ref, assets: assets)
            guard let file = try? Stereo.read(url), file.count > 0 else {
                missing.append(ref.src)
                continue
            }
            if let stem = SceneMix.stem(ProjectSound.withDefaultGain(ref), file: file, duration: duration) {
                tracks.append(Track(stem))
            }
        }
        for ref in project.soundtrack ?? [] where ref.mute == true {
            diagnostics.append(
                Scene.AudioDiagnostic(
                    id: ref.mixID(isReference: false), src: ref.src, role: ref.role,
                    muted: true, intensityExcluded: false))
        }
        let context = Context(
            duration: duration, mix: mix, tracks: tracks, missing: missing, diagnostics: diagnostics, scope: "joined")
        return (exported, run(arc: arc, context: context))
    }

    struct Track {
        let id: String
        let role: String
        let start: Int
        let audio: Stereo
        var range: Range<Int> { start..<(start + audio.count) }

        init(_ stem: SceneMix.Stem, offset: Int = 0) {
            id = stem.id
            role = stem.ref.role ?? (stem.isReference ? "voice" : "sfx")
            start = offset + stem.start
            audio = stem.audio
        }
    }

    struct Context {
        let duration: Double
        let mix: Stereo
        let tracks: [Track]
        let missing: [String]
        let diagnostics: [Scene.AudioDiagnostic]
        let scope: String
    }

    struct CheckResult {
        var findings: [Finding] = []
        var passes: [String] = []
        var unavailable: [String] = []
    }

    private static func run(arc: SoundArc, context: Context) -> Report {
        var report = Report(findings: [], passes: [], unavailable: [], checked: 0, scope: context.scope)
        func record(_ result: CheckResult) {
            report.checked += 1
            report.findings += result.findings
            report.passes += result.passes
            report.unavailable += result.unavailable
        }
        if arc.music == "none" {
            report.passes.append("arc opts out of added music (music:\"none\"); no score warning forced")
        }
        for requirement in arc.effectiveRequirements(sceneDuration: context.duration) {
            record(checkRequired(requirement, context: context))
        }
        for turn in arc.turns { record(checkTurn(turn, context: context)) }
        for foreground in arc.foreground { record(checkForeground(foreground, context: context)) }
        if !arc.motifs.isEmpty {
            report.unavailable.append(
                "\(arc.motifs.count) motif declaration(s) are stored but motif similarity is not measured")
        }
        // Rank violations before possibilities/unknowns, then by importance score; cap at three.
        let order: [Severity: Int] = [.violation: 0, .possible: 1, .unknown: 2]
        report.findings.sort {
            let a = order[$0.severity] ?? 3, b = order[$1.severity] ?? 3
            if a != b { return a < b }
            if abs($0.score - $1.score) > 1e-9 { return $0.score > $1.score }
            return $0.title < $1.title
        }
        report.findings = Array(report.findings.prefix(3))
        return report
    }
}
