import Foundation

public enum DirectorReview {
    public static let maxRepairs = 2

    public enum Failure: Error, Equatable, Sendable {
        case invalid
        case stale
        case noPlayableScene
    }

    public struct StemSummary: Codable, Equatable, Sendable {
        public var id: String
        public var src: String
        public var role: String
        public var from: Double
        public var to: Double
        public var isReference: Bool

        public init(id: String, src: String, role: String, from: Double, to: Double, isReference: Bool) {
            self.id = id
            self.src = src
            self.role = role
            self.from = from
            self.to = to
            self.isReference = isReference
        }
    }

    public struct TextSummary: Codable, Equatable, Sendable {
        public var id: String
        public var text: String
        public var start: Double
        public var end: Double

        public init(id: String, text: String, start: Double, end: Double) {
            self.id = id
            self.text = text
            self.start = start
            self.end = end
        }
    }

    public struct Evidence: Sendable {
        public var sceneID: String
        public var revisions: [String: Int]
        public var fingerprint: Data
        public var frameTimes: [Double]
        public var openingFrameCount: Int
        public var framePaths: [String]
        public var laterFramesPath: String? = nil
        public var passageSheetPath: String? = nil
        public var audioSheetPath: String?
        public var mixReportText: String
        public var stems: [StemSummary]
        public var textNodes: [TextSummary]
        public var audioState: AudioSceneState
        public var analysis: BriefAnalysis
        public var brief: String
        public var audioEvidenceMode: String

        public init(
            sceneID: String, revisions: [String: Int], fingerprint: Data, frameTimes: [Double],
            openingFrameCount: Int, framePaths: [String], audioSheetPath: String?, mixReportText: String,
            stems: [StemSummary], textNodes: [TextSummary], audioState: AudioSceneState, analysis: BriefAnalysis,
            brief: String, audioEvidenceMode: String = "sheet+stats"
        ) {
            self.sceneID = sceneID
            self.revisions = revisions
            self.fingerprint = fingerprint
            self.frameTimes = frameTimes
            self.openingFrameCount = openingFrameCount
            self.framePaths = framePaths
            self.audioSheetPath = audioSheetPath
            self.mixReportText = mixReportText
            self.stems = stems
            self.textNodes = textNodes
            self.audioState = audioState
            self.analysis = analysis
            self.brief = brief
            self.audioEvidenceMode = audioEvidenceMode
        }

        public var allImagePaths: [String] {
            framePaths + (passageSheetPath.map { [$0] } ?? []) + (audioSheetPath.map { [$0] } ?? [])
        }

        public var coldReadImagePaths: [String] {
            Array(framePaths.prefix(max(1, openingFrameCount)))
                + (laterFramesPath.map { [$0] } ?? []) + (audioSheetPath.map { [$0] } ?? [])
        }
    }

    public struct Evaluation: Equatable, Sendable {
        public var verdict: DirectorVerdict
        public var passed: Bool
        public var findings: [DirectorVerdict.Finding]
        public var hardReasons: [String]
        public var summary: String
        public var gapLine: String
        public var revisePrompt: String
    }

    /// Dense opening (0–3s) plus whole-arc samples, strictly increasing and capped at ContactSheet.maxFrames (12).
    public static func sampleTimes(duration: Double, fps: Double) -> [Double] {
        let safeDuration = max(0, duration.isFinite ? duration : 1)
        let safeFPS = max(1, fps.isFinite ? fps : 30)
        // Match export even when the shot ends partway through a frame.
        let lastFrame = max(0, ceil(safeDuration * safeFPS) - 1) / safeFPS

        var candidates: [Double] = []
        if safeDuration <= 3.0 {
            let count = min(6, max(2, Int(ceil(safeDuration * 2))))
            for i in 0..<count {
                let frac = Double(i) / Double(max(1, count - 1))
                candidates.append(frac * lastFrame)
            }
        } else {
            // Dense opening (0–3s) every ~0.5s.
            let opening = [0.15, 0.65, 1.15, 1.65, 2.15, 2.65]
            candidates += opening.filter { $0 < safeDuration }
            // Whole-arc beats from 3s to ending.
            let tailFractions = [0.35, 0.50, 0.65, 0.82]
            for frac in tailFractions {
                let t = safeDuration * frac
                if t > 2.95 && t < lastFrame - 0.1 {
                    candidates.append(t)
                }
            }
            candidates.append(lastFrame)
        }

        var unique: [Double] = []
        for t in candidates.sorted() {
            let clamped = min(lastFrame, max(0, (t * safeFPS).rounded() / safeFPS))
            if let prev = unique.last, clamped == prev { continue }
            unique.append(clamped)
            if unique.count == ContactSheet.maxFrames { break }
        }
        return unique.isEmpty ? [0] : unique
    }

    static func repairTimes(duration: Double, fps: Double, at: Double) -> [Double] {
        let last = max(0, ceil(duration * fps) - 1)
        let step = min(max(1, 0.35 * fps), last / 6)
        let start = min(max(0, at * fps - 2 * step), max(0, last - 6 * step))
        let frames = (0...6).map { (start + Double($0) * step).rounded() }
        return Set(frames).sorted().map { $0 / fps }
    }

    // Keep the broad samples stable for comparisons. A gesture between them can
    // be the entire repair, so compare the same local sequence on both passes.
    static func repairStrip(sceneID: String, project: URL, at: Double) throws -> Data {
        try Task.checkCancellation()
        let store = try ProjectStore(url: project)
        let scene = try store.scene(sceneID)
        let fps = max(1, scene.fps ?? store.project.fps)
        let times = repairTimes(duration: scene.duration, fps: fps, at: at)
        let (w, h) = store.project.size(for: scene)
        let sheet = try ContactSheet.render(
            renderer: Renderer(), scene: scene, project: store.project, assets: store.assetsURL,
            times: times, scale: min(1, 400 / Double(max(w, h))))
        guard let jpeg = ContactSheet.jpeg(sheet, quality: 0.91) else { throw Failure.invalid }
        return jpeg
    }

    public static func extractTextInventory(scene: Scene) -> [TextSummary] {
        var result: [TextSummary] = []
        for node in scene.nodes where node.type == "text" {
            let value: String
            if let prop = node.props["text"] {
                switch prop {
                case .value(let v):
                    value = v.string ?? ""
                case .keys(let keys):
                    let pieces = keys.compactMap { $0.v.string }.filter { !$0.isEmpty }
                    value = pieces.joined(separator: " / ")
                case .expr(let expr):
                    value = expr
                }
            } else {
                value = ""
            }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            result.append(
                TextSummary(
                    id: node.id, text: String(trimmed.prefix(240)),
                    start: node.start ?? 0, end: node.end ?? scene.duration))
        }
        return result
    }

    public static func targetScene(in store: ProjectStore, before: [String: Int]) -> String? {
        let ordered = store.orderedScenes.filter { !$0.isDraft }
        let changed = ordered.filter { scene in
            guard !scene.nodes.isEmpty || !scene.audibleClips.isEmpty else { return false }
            return before[scene.id] != scene.rev
        }
        return changed.last?.id
    }

    public static func snapshotPlayableRevisions(project: URL) -> [String: Int] {
        guard let store = try? ProjectStore(url: project) else { return [:] }
        var out: [String: Int] = [:]
        for scene in store.orderedScenes where !scene.isDraft {
            out[scene.id] = scene.rev
        }
        return out
    }

    public static func validateRevisions(_ revisions: [String: Int], project: URL) throws {
        let store = try ProjectStore(url: project)
        for (id, rev) in revisions where try store.scene(id).rev != rev {
            throw Failure.stale
        }
    }
}
