import CoreGraphics
import Foundation

public struct SceneIssue: Equatable, Sendable {
    public enum Category: String, Sendable { case layout, space, motion, contrast }
    public enum Severity: String, Sendable { case error, warning }

    public var severity: Severity
    public var category: Category
    public var node: String?
    public var time: Double?
    public var message: String

    public init(severity: Severity, category: Category, node: String? = nil, time: Double? = nil, message: String) {
        self.severity = severity
        self.category = category
        self.node = node
        self.time = time
        self.message = message
    }

    public var line: String {
        let who = node ?? "scene"
        let at = time.map { "@\(Format.number($0))s" } ?? ""
        return "\(severity.rawValue) [\(category.rawValue)] \(who)\(at): \(message)"
    }
}

public enum SceneCritic {
    struct LayoutState {
        var clippedNodes = Set<String>()
        var overlapPairs = Set<String>()
        var contrastNodes = Set<String>()
        var clutterWarned = false
        var shortWarned = Set<String>()
        var tinyWarned = Set<String>()
        var upscaleWarned = Set<String>()
        var distortionWarned = Set<String>()
        var imageSizes: [String: CGSize?] = [:]
        var duplicateHeroWarned = Set<String>()
    }

    public static func report(_ issues: [SceneIssue]) -> String {
        issues.isEmpty ? "no issues" : issues.map(\.line).joined(separator: "\n")
    }

    public static func analyze(
        _ scene: Scene, project: Project, expr: ExprEngine = ExprEngine(), assets: URL? = nil
    ) -> [SceneIssue] {
        analyzeCore(scene, project: project, expr: expr, assets: assets, frames: [])
    }

    /// Same analysis as `analyze`, plus contrast checks for image-backed text using actual
    /// rendered full-frame pixels (for example frames obtained from render_frames).
    public static func analyze(
        _ scene: Scene, project: Project, expr: ExprEngine = ExprEngine(), assets: URL? = nil,
        frames: [(time: Double, image: CGImage)]
    ) -> [SceneIssue] {
        analyzeCore(scene, project: project, expr: expr, assets: assets, frames: frames)
    }

    private static func analyzeCore(
        _ scene: Scene, project: Project, expr: ExprEngine, assets: URL?,
        frames: [(time: Double, image: CGImage)]
    ) -> [SceneIssue] {
        guard scene.duration > 0 else { return [] }
        let theme = scene.theme(over: project.theme)
        let ev = Evaluator(theme: theme, expr: expr)
        ev.variant = project.activeVariant
        ev.fps = scene.fps ?? project.fps
        let (cw, ch) = project.size(for: scene)
        let W = Double(cw), H = Double(ch)
        let times = sampleTimes(scene)
        let samples = times.map { ($0, ev.evaluate(scene, T: $0)) }

        var issues: [SceneIssue] = []
        var state = LayoutState()
        for (T, nodes) in samples {
            issues += checkFrame2D(
                nodes: nodes, time: T, scene: scene, width: W, height: H, evaluator: ev, assets: assets,
                state: &state)
        }
        issues += checkSpanAndSize(scene, width: W, height: H, state: &state)
        issues += checkSpace(scene, samples: samples, width: W, height: H, evaluator: ev, rendered: frames.map(\.time))
        issues += checkLighting(scene, samples: samples, evaluator: ev)
        issues += checkMotion(scene, samples: samples, fps: ev.fps)
        if let camera = CameraMotionReview.inspect(scene, width: W, height: H, evaluator: ev) {
            issues.append(
                SceneIssue(
                    severity: .warning, category: .motion, node: "camera", time: camera.first, message: camera.note))
        }
        issues += checkCompetingMotion(scene, samples: samples, width: W, height: H, evaluator: ev)
        if !frames.isEmpty {
            issues += checkSampledContrast(
                scene, evaluator: ev, width: W, height: H, frames: frames, existing: issues)
        }
        return sorted(issues)
    }

    static func sorted(_ issues: [SceneIssue]) -> [SceneIssue] {
        issues.sorted {
            if $0.severity != $1.severity { return $0.severity == .error }
            if $0.category != $1.category { return $0.category.rawValue < $1.category.rawValue }
            return ($0.time ?? -1) < ($1.time ?? -1)
        }
    }

    static func sampleTimes(_ scene: Scene) -> [Double] {
        let d = scene.duration
        var raw = [0.1, 0.25, 0.45, 0.65, 0.85, 0.96].map { ($0 * d).rounded(places: 2) }
        for n in scene.nodes where n.type != "group" {
            let a = max(0, n.start ?? 0), b = min(d, n.end ?? d)
            if b > a { raw.append(((a + b) / 2).rounded(places: 2)) }
        }
        raw.sort()
        var merged: [Double] = []
        for t in raw where t >= 0 && t <= d {
            if let last = merged.last, abs(t - last) < 0.08 { continue }
            merged.append(t)
        }
        if merged.count <= 12 { return merged }
        let step = Double(merged.count - 1) / 11.0
        return (0..<12).map { merged[Int((Double($0) * step).rounded())] }
    }
}
