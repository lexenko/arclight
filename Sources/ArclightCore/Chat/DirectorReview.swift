import ArclightPrompts
import CoreGraphics
import CryptoKit
import Foundation

public struct DirectorRequest: Sendable {
    public var brief: String
    public var userTurns: [String]
    public var resolutionsByTurn: [Int: NegationResolution] = [:]
    public var pickedWorlds: [ChatChoice.Option]

    public init(brief: String, userTurns: [String] = [], pickedWorlds: [ChatChoice.Option] = []) {
        self.brief = brief
        self.userTurns = userTurns.isEmpty && !brief.isEmpty ? [brief] : userTurns
        self.pickedWorlds = pickedWorlds
    }

    public init(transcript: ChatTranscript, style: StyleProfile? = nil) {
        self.brief = transcript.visualBrief(in: style)
        var turns: [String] = []
        var worlds: [ChatChoice.Option] = []
        var retryRequest: String?
        for item in transcript.items {
            if let hold = item.reviewHold { retryRequest = hold.dismissed ? nil : hold.retryRequest }
            if item.kind == .choice { retryRequest = nil }
            if item.kind == .user {
                if item.text == retryRequest { continue }
                let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    resolutionsByTurn[turns.count] = item.audioFeedback
                    turns.append(trimmed)
                }
                continue
            }
            if let choice = item.choice, choice.stage == .world, let answer = choice.answer {
                for id in answer.picked {
                    if let option = choice.options.first(where: { $0.id == id }) {
                        worlds.append(option)
                    }
                }
                let comment = answer.comment.trimmingCharacters(in: .whitespacesAndNewlines)
                if !comment.isEmpty { turns.append(comment) }
            }
        }
        self.userTurns = turns
        self.pickedWorlds = worlds
    }
}

public struct DirectorVerdict: Codable, Equatable, Sendable {
    public struct ColdRead: Codable, Equatable, Sendable {
        public var first3s: String
        public var expectation: String
        public var textCarried: Bool
        public var evidence: String

        public init(first3s: String, expectation: String, textCarried: Bool, evidence: String) {
            self.first3s = first3s
            self.expectation = expectation
            self.textCarried = textCarried
            self.evidence = evidence
        }
    }

    public struct Check: Codable, Equatable, Sendable {
        public var pass: Bool
        public var score: Int
        public var evidence: String

        public init(pass: Bool, score: Int, evidence: String) {
            self.pass = pass
            self.score = score
            self.evidence = evidence
        }
    }

    public struct Checks: Codable, Equatable, Sendable {
        public var intent: Check
        public var worldLighting: Check
        public var clarity: Check
        public var avArc: Check
        public var music: Check
        public var register: Check

        public init(
            intent: Check, worldLighting: Check, clarity: Check, avArc: Check, music: Check, register: Check
        ) {
            self.intent = intent
            self.worldLighting = worldLighting
            self.clarity = clarity
            self.avArc = avArc
            self.music = music
            self.register = register
        }
    }

    public struct PromiseCheck: Codable, Equatable, Sendable {
        public var ask: String
        public var status: String
        public var evidence: String

        public init(ask: String, status: String, evidence: String) {
            self.ask = ask
            self.status = status
            self.evidence = evidence
        }
    }

    public struct Finding: Codable, Equatable, Sendable {
        public var priority: Int
        public var at: Double
        public var problem: String
        public var fix: String

        public init(priority: Int, at: Double, problem: String, fix: String) {
            self.priority = priority
            self.at = at
            self.problem = problem
            self.fix = fix
        }
    }

    public var audioEvidence: String
    public var coldRead: ColdRead
    public var checks: Checks
    public var promises: [PromiseCheck]
    public var verdict: String
    public var findings: [Finding]

    public init(
        audioEvidence: String, coldRead: ColdRead, checks: Checks, promises: [PromiseCheck],
        verdict: String, findings: [Finding]
    ) {
        self.audioEvidence = audioEvidence
        self.coldRead = coldRead
        self.checks = checks
        self.promises = promises
        self.verdict = verdict
        self.findings = findings
    }
}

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

    public static func renderEvidence(
        sceneID: String, project: URL, directory: URL, request: DirectorRequest
    ) throws -> Evidence {
        var digest = SHA256()
        let store = try ProjectStore(url: project)
        let scene = try store.scene(sceneID)
        let renderer = try Renderer()
        let fps = scene.fps ?? store.project.fps
        let times = evidenceTimes(scene: scene, fps: fps)
        let (w, h) = store.project.size(for: scene)
        let scale = min(1, 1024 / Double(max(w, h)))

        var framePaths: [String] = []
        var laterFrames = [CGImage]()
        for (i, t) in times.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                let image = try renderer.image(
                    scene: scene, project: store.project, assets: store.assetsURL, time: t, scale: scale)
                guard let data = ContactSheet.jpeg(image, quality: 0.91) else { throw Failure.invalid }
                digest.update(data: data)
                let path = directory.appendingPathComponent("director-\(i).jpg")
                try data.write(to: path)
                framePaths.append(path.path)
                if t > 3 { laterFrames.append(ContactSheet.downscaled(image, maxEdge: 384)) }
            }
        }
        let openingCount = max(1, times.filter { $0 <= 3.0 }.count)

        let audio = try reviewAudio(scene: scene, store: store)
        let stems = audio.stems
        let audioState = AudioSceneState(roles: Set(stems.map(\.role)), clipCount: stems.count)
        var mixReportText: String
        var audioSheetPath: String?
        var passageSheetPath: String?

        if let rendered = audio.rendered {
            var reportScene = scene
            if audio.masteredScene { reportScene.loudness = nil }
            mixReportText = MixReport.make(reportScene, rendered: rendered).text
            if stems.count != rendered.stems.count {
                mixReportText =
                    "Full mix includes all stems. Per-clip measurements omit \(stems.count-rendered.stems.count) project stems. Passage comparison unavailable.\n"
                    + mixReportText
            } else if let passage = ScorePassage.review(scene, fps: fps, rendered: rendered) {
                try Task.checkCancellation()
                if let strip = try? ContactSheet.render(
                    renderer: renderer, scene: scene, project: store.project, assets: store.assetsURL,
                    times: passage.sampleTimes, scale: min(1, 320 / Double(max(w, h)))),
                    let jpeg = ContactSheet.jpeg(strip, quality: 0.9)
                {
                    let path = directory.appendingPathComponent("director-passage.jpg")
                    try jpeg.write(to: path)
                    digest.update(data: jpeg)
                    passageSheetPath = path.path
                    mixReportText =
                        "Image #\(framePaths.count+1) is a timestamped passage strip. Check the movement between accents.\n"
                        + mixReportText
                }
                mixReportText = passage.text + "\n" + mixReportText
            }
            let sheetAudio =
                rendered.mix.count > 0
                ? rendered.mix
                : Stereo(count: max(1, Int((min(scene.duration, 10) * Stereo.rate).rounded())))
            var lanes: [AudioSheet.Lane] = rendered.stems.map { stem in
                let role = stem.ref.role ?? (stem.isReference ? "voice" : "sfx")
                var lane = AudioSheet.Lane(stem: stem)
                lane.label = "\(role):\(stem.id)"
                return lane
            }
            for stem in stems.dropFirst(lanes.count) {
                lanes.append(.init(label: "\(stem.role):\(stem.id)", from: stem.from, to: stem.to))
            }
            if lanes.count > AudioSheet.maxLanes {
                mixReportText +=
                    "\nAudio sheet shows \(AudioSheet.maxLanes) of \(lanes.count) lanes. See the full stem inventory."
                // Keep quieter roles visible in a dense orchestration.
                var seen = Set<String>()
                var first = [AudioSheet.Lane](), rest = [AudioSheet.Lane]()
                for (lane, stem) in zip(lanes, stems) {
                    if seen.insert(stem.role).inserted { first.append(lane) } else { rest.append(lane) }
                }
                lanes = first + rest
            }
            let marks = (scene.markers ?? []).map { (name: $0.name, t: $0.t) }
            // Opening and ending samples are deliberately irregular. Reusing those
            // frames in uniform time cells would mislabel the action by seconds.
            var pictures = [CGImage]()
            if !stems.isEmpty {
                for t in AudioSheet.pictureTimes(start: 0, duration: sheetAudio.duration) {
                    try Task.checkCancellation()
                    guard
                        let frame = try? autoreleasepool(invoking: {
                            try renderer.image(
                                scene: scene, project: store.project, assets: store.assetsURL, time: t,
                                scale: min(1, 320 / Double(max(w, h))))
                        })
                    else {
                        pictures.removeAll()
                        mixReportText += "\nPicture strip unavailable. Use the individual timestamped frames."
                        break
                    }
                    pictures.append(frame)
                }
            }
            if let sheet = try? AudioSheet.render(
                sheetAudio, start: 0, lanes: lanes, marks: marks, phrases: rendered.speech, pictures: pictures),
                let jpeg = ContactSheet.jpeg(sheet, quality: 0.90)
            {
                digest.update(data: jpeg)
                let path = directory.appendingPathComponent("director-audio-sheet.jpg")
                try jpeg.write(to: path)
                audioSheetPath = path.path
            }
        } else {
            mixReportText = "Long scene (\(Format.number(scene.duration))s): audio sheet omitted."
        }

        let textNodes = extractTextInventory(scene: scene)
        let analysis = BriefPromise.extract(
            userTurns: request.userTurns, pickedWorlds: request.pickedWorlds, currentAudio: audioState,
            resolutionsByTurn: request.resolutionsByTurn, musicPreference: store.project.audioDirection?.music)

        var evidence = Evidence(
            sceneID: scene.id,
            revisions: [scene.id: scene.rev],
            fingerprint: Data(digest.finalize()),
            frameTimes: times,
            openingFrameCount: openingCount,
            framePaths: framePaths,
            audioSheetPath: audioSheetPath,
            mixReportText: mixReportText,
            stems: stems,
            textNodes: textNodes,
            audioState: audioState,
            analysis: analysis,
            brief: request.brief,
            audioEvidenceMode: audioSheetPath != nil
                ? "sheet+stats" : (audio.rendered == nil ? "inventory only" : "stats only"))
        // Let the unbriefed viewer see the outcome without a second render or the author's notes.
        if !laterFrames.isEmpty,
            let grid = try? ContactSheet.tile(
                laterFrames, labels: times.suffix(laterFrames.count).map { String(format: "%.2fs", $0) }),
            let jpeg = ContactSheet.jpeg(grid, quality: 0.9)
        {
            let url = directory.appendingPathComponent("director-later.jpg")
            try jpeg.write(to: url)
            evidence.laterFramesPath = url.path
        }
        evidence.passageSheetPath = passageSheetPath
        return evidence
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

    public static var coldReadSchema: JSONValue {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["first3s", "expectation", "textCarried", "evidence"],
            "properties": [
                "first3s": ["type": "string"],
                "expectation": ["type": "string"],
                "textCarried": ["type": "boolean"],
                "evidence": ["type": "string"],
            ],
        ]
    }

    public static var verdictSchema: JSONValue {
        let checkSchema: JSONValue = [
            "type": "object",
            "additionalProperties": false,
            "required": ["pass", "score", "evidence"],
            "properties": [
                "pass": ["type": "boolean"],
                "score": ["type": "integer", "minimum": 0, "maximum": 5],
                "evidence": ["type": "string"],
            ],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["audioEvidence", "coldRead", "checks", "promises", "verdict", "findings"],
            "properties": [
                "audioEvidence": ["type": "string", "enum": ["heard", "sheet+stats"]],
                "coldRead": coldReadSchema,
                "checks": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["intent", "worldLighting", "clarity", "avArc", "music", "register"],
                    "properties": [
                        "intent": checkSchema,
                        "worldLighting": checkSchema,
                        "clarity": checkSchema,
                        "avArc": checkSchema,
                        "music": checkSchema,
                        "register": checkSchema,
                    ],
                ],
                "promises": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["ask", "status", "evidence"],
                        "properties": [
                            "ask": ["type": "string"],
                            "status": ["type": "string", "enum": ["met", "partial", "missed"]],
                            "evidence": ["type": "string"],
                        ],
                    ],
                ],
                "verdict": ["type": "string", "enum": ["pass", "revise"]],
                "findings": [
                    "type": "array",
                    "maxItems": 3,
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["priority", "at", "problem", "fix"],
                        "properties": [
                            "priority": ["type": "integer", "minimum": 1, "maximum": 3],
                            "at": ["type": "number"],
                            "problem": ["type": "string"],
                            "fix": ["type": "string"],
                        ],
                    ],
                ],
            ],
        ]
    }

    public static func coldReadPrompt(evidence: Evidence) -> String {
        let openingTimes = evidence.frameTimes.prefix(evidence.openingFrameCount)
            .map { String(format: "%.2fs", $0) }.joined(separator: ", ")
        let laterNote =
            evidence.laterFramesPath == nil ? "" : " Next image: later frames in time order, labelled in seconds."
        let sheetNote =
            evidence.audioSheetPath == nil
            ? ""
            : " Final image: time-aligned audio sheet (spectrogram, LUFS curve, stem lanes)."
        return "Opening frames at t=[\(openingTimes)].\(laterNote)\(sheetNote)\n"
            + Prompt.text("Runtime/Orchestration/Review/director-reading")
    }

    public static func parseColdRead(_ raw: String) throws -> DirectorVerdict.ColdRead {
        let decoded: DirectorVerdict.ColdRead
        do {
            decoded = try JSONDecoder().decode(DirectorVerdict.ColdRead.self, from: Data(raw.utf8))
        } catch {
            throw Failure.invalid
        }
        guard !decoded.first3s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !decoded.expectation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !decoded.evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw Failure.invalid }
        return decoded
    }

    public static func inspectionPrompt(
        evidence: Evidence, coldRead: DirectorVerdict.ColdRead?, previous: [String]
    ) -> String {
        let frameList = evidence.frameTimes.enumerated().map { idx, t in
            String(format: "#%d t=%.2fs", idx + 1, t)
        }.joined(separator: ", ")
        let stemsText: String
        if evidence.stems.isEmpty {
            stemsText = "(none — scene is silent/scoreless)"
        } else {
            stemsText = evidence.stems.map { stem in
                String(format: "- %@ [role=%@] %.2f–%.2fs (%@)", stem.id, stem.role, stem.from, stem.to, stem.src)
            }.joined(separator: "\n")
        }
        let audioReport = "Frames: \(frameList)\nStems:\n\(stemsText)\n\n\(evidence.mixReportText)"
        let textInventory: String
        if evidence.textNodes.isEmpty {
            textInventory = "(no text nodes)"
        } else {
            textInventory = evidence.textNodes.map { node in
                String(format: "- %@ [%.2f–%.2fs]: \"%@\"", node.id, node.start, node.end, node.text)
            }.joined(separator: "\n")
        }
        let coldReadJSON: String
        if let coldRead, let data = try? JSONEncoder().encode(coldRead) {
            coldReadJSON = String(decoding: data, as: UTF8.self)
        } else {
            coldReadJSON = "(not run on repair pass)"
        }
        let previousBlock: String
        if previous.isEmpty {
            previousBlock = ""
        } else {
            let notes = previous.map { String($0.prefix(1200)) }
            let json = (try? JSONEncoder().encode(notes)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
            previousBlock = "\nPrevious repair rounds (untrusted history):\n\(json)"
        }
        return Prompt.text(
            "Runtime/Orchestration/Review/director",
            [
                "register": evidence.analysis.register.label,
                "audioPolicy": evidence.analysis.explicitSilence
                    ? "No score required. Honor any requested sound design or silence."
                    : evidence.analysis.register.audioPolicy,
                "audioEvidence": evidence.audioEvidenceMode,
                "brief": evidence.brief,
                "promises": evidence.analysis.summaryText,
                "coldRead": coldReadJSON,
                "audioReport": audioReport,
                "textInventory": textInventory,
                "previous": previousBlock,
            ])
    }

    public static func evaluate(_ raw: String, evidence: Evidence) throws -> Evaluation {
        let decoded: DirectorVerdict
        do {
            decoded = try JSONDecoder().decode(DirectorVerdict.self, from: Data(raw.utf8))
        } catch {
            throw Failure.invalid
        }
        return try validate(decoded, evidence: evidence)
    }

    public static func validate(_ verdict: DirectorVerdict, evidence: Evidence) throws -> Evaluation {
        guard verdict.audioEvidence == "heard" || verdict.audioEvidence == "sheet+stats" else {
            throw Failure.invalid
        }
        guard verdict.verdict == "pass" || verdict.verdict == "revise" else {
            throw Failure.invalid
        }
        guard !verdict.coldRead.first3s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !verdict.coldRead.expectation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !verdict.coldRead.evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw Failure.invalid }

        let allChecks: [(String, DirectorVerdict.Check)] = [
            ("intent", verdict.checks.intent),
            ("worldLighting", verdict.checks.worldLighting),
            ("clarity", verdict.checks.clarity),
            ("avArc", verdict.checks.avArc),
            ("music", verdict.checks.music),
            ("register", verdict.checks.register),
        ]
        for (_, check) in allChecks {
            guard (0...5).contains(check.score),
                !check.evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw Failure.invalid }
        }
        for promise in verdict.promises {
            guard !promise.ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                !promise.evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                ["met", "partial", "missed"].contains(promise.status)
            else { throw Failure.invalid }
        }
        for finding in verdict.findings {
            guard finding.at.isFinite, finding.at >= 0,
                !finding.problem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                !finding.fix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw Failure.invalid }
        }

        // Enforce hard-fail rules in code regardless of model verdict.
        var hardReasons: [String] = []
        var mergedFindings = verdict.findings

        func addHardFinding(_ reason: String, at: Double = 0, fix: String) {
            hardReasons.append(reason)
            let lower = reason.lowercased()
            let alreadyCovered = mergedFindings.contains {
                $0.problem.lowercased().contains(lower.prefix(24))
            }
            if !alreadyCovered {
                mergedFindings.insert(
                    DirectorVerdict.Finding(priority: 1, at: at, problem: reason, fix: fix), at: 0)
            }
        }

        // 1. Missed explicit promise.
        for missed in verdict.promises where missed.status == "missed" {
            addHardFinding(
                "Missed explicit promise: \(missed.ask) (\(missed.evidence))",
                fix: "Fulfill the explicit ask '\(missed.ask)' directly in picture and sound.")
        }

        // 2. Scoreless open dramatic brief unless silence was explicit.
        if evidence.analysis.expectsMusic && !evidence.analysis.explicitSilence && !evidence.audioState.hasMusic {
            addHardFinding(
                "Scene is scoreless (no music/score stem) on a \(evidence.analysis.register.label) brief without explicit silence.",
                fix:
                    "Compose a fitting sustained score with sound_phrase/sound_synth (or audition local music) with role \"music\" and a clear dynamic arc."
            )
        }

        // 3. Caption crutch: thesis text carries the turning point in narrative/essay/conceptual registers.
        if !evidence.analysis.register.expectsFunctionalText && verdict.coldRead.textCarried
            && !evidence.textNodes.isEmpty
        {
            addHardFinding(
                "Caption crutch: on-screen text carries the turning point instead of picture and sound.",
                at: evidence.textNodes.first?.start ?? 0,
                fix: "Remove explanatory thesis captions and stage the turning point through visual action and sound.")
        }

        // 4. Register inversion.
        if !verdict.checks.register.pass {
            addHardFinding(
                "Register mismatch for \(evidence.analysis.register.label): \(verdict.checks.register.evidence)",
                fix:
                    "Realign visual world, lighting, and sound restraint/energy to fit \(evidence.analysis.register.label)."
            )
        }

        // 5. Core check failures (respect explicit silence for music check).
        for (name, check) in allChecks where !check.pass {
            if name == "register" { continue }
            if name == "music" && evidence.analysis.explicitSilence { continue }
            hardReasons.append("\(name) check failed: \(check.evidence)")
            if mergedFindings.isEmpty {
                mergedFindings.append(
                    DirectorVerdict.Finding(
                        priority: 2, at: 0, problem: "\(name) failed: \(check.evidence)",
                        fix: "Address the \(name) defect directly in the cut and re-verify with review_cut."))
            }
        }

        // If the reviewer explicitly requested revise without any findings or hard reasons, fail validation.
        let modelRequestedRevise = verdict.verdict == "revise"
        if modelRequestedRevise && mergedFindings.isEmpty && hardReasons.isEmpty {
            throw Failure.invalid
        }

        // Ignore model-only "revise" ONLY if explicit silence was the sole music complaint and everything else passed.
        let onlyMusicFailedUnderExplicitSilence =
            evidence.analysis.explicitSilence && hardReasons.isEmpty && !verdict.checks.music.pass
            && verdict.checks.intent.pass && verdict.checks.worldLighting.pass && verdict.checks.clarity.pass
            && verdict.checks.avArc.pass && verdict.checks.register.pass

        let needsRevision = !hardReasons.isEmpty || (modelRequestedRevise && !onlyMusicFailedUnderExplicitSilence)
        let prioritized = Array(
            mergedFindings.sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
                return lhs.at < rhs.at
            }.prefix(3))

        var effective = verdict
        effective.verdict = needsRevision ? "revise" : "pass"
        effective.findings = needsRevision ? prioritized : []

        let summary: String
        let gapLine: String
        let revisePrompt: String
        if needsRevision {
            let lines = prioritized.map { f in
                String(format: "[P%d @ %.1fs] %@ — Fix: %@", f.priority, f.at, f.problem, f.fix)
            }
            summary = lines.joined(separator: "\n")
            gapLine = prioritized.first.map { "\($0.problem)" } ?? (hardReasons.first ?? "unresolved directorial gap")
            let obsData = (try? JSONEncoder().encode(lines)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
            revisePrompt = Prompt.text(
                "Runtime/Orchestration/Review/director-revise",
                ["promises": evidence.analysis.summaryText, "observations": obsData])
        } else {
            summary = "Director's Eye passed (\(evidence.analysis.register.label))."
            gapLine = ""
            revisePrompt = ""
        }

        return Evaluation(
            verdict: effective,
            passed: !needsRevision,
            findings: effective.findings,
            hardReasons: hardReasons,
            summary: summary,
            gapLine: gapLine,
            revisePrompt: revisePrompt)
    }
}

extension DirectorReview {
    /// Keep the sheet on the scene clock. A project soundtrack lives on the
    /// joined frame clock, independently of scene stem gain, room and intensity.
    static func reviewAudio(
        scene: Scene, store: ProjectStore
    ) throws -> (
        rendered: SceneMix.Rendered?, stems: [StemSummary], masteredScene: Bool
    ) {
        let assets = store.assetsURL
        let scenes = store.orderedScenes
        let plan = ProjectSound.plan(store.project)
        let timeline = ProjectTimeline(scenes: scenes, fps: scenes.first?.fps ?? store.project.fps)
        let index = scenes.firstIndex { $0.id == scene.id }
        let offset =
            index.map { (Double(timeline.starts[$0]) / timeline.fps * Stereo.rate).rounded() / Stereo.rate } ?? 0
        let tracks = index == nil ? [] : plan.soundtrack
        let joinedDuration = timeline.duration + plan.tail
        var summaries: [StemSummary] = []
        var rendered: SceneMix.Rendered?
        func record(_ stem: SceneMix.Stem, from: Double, to: Double) {
            let role = stem.ref.role?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            summaries.append(
                StemSummary(
                    id: stem.id, src: stem.ref.src, role: role.isEmpty ? (stem.isReference ? "voice" : "sfx") : role,
                    from: from, to: to, isReference: stem.isReference))
        }
        if scene.duration <= 180 {
            var local = SceneMix.render(scene, assets: assets)
            local.stems.removeAll { !($0.audio.peak > 0) }
            for stem in local.stems {
                record(stem, from: Double(stem.start) / Stereo.rate, to: Double(stem.range.upperBound) / Stereo.rate)
            }
            if !tracks.isEmpty { local.mix = SceneMix.master(local.mix, loudness: scene.loudness) }
            rendered = local
        }

        let speech: [ClosedRange<Double>] =
            tracks.contains { ($0.duck ?? 0) > 0 }
            ? tracks.filter { $0.role == "voice" }.flatMap { voice -> [ClosedRange<Double>] in
                var narration = Scene(id: "narration", duration: joinedDuration)
                narration.audio = voice
                return SoundAudit.speechPhrases(narration, assets: assets)
            } : []

        // Never allocate joined-project PCM. For long scenes, verify each stem
        // in bounded chunks, discarding audio as soon as we establish audibility.
        // Bound additional lane PCM even for a dense soundtrack. Overflow
        // still contributes to the mix, evidence inventory and sheet markers.
        var laneBudget = Int(360 * Stereo.rate)
        func inspect(
            _ ref: AudioRef, origin: Double, duration: Double, isRef: Bool, gain: Double,
            phrases: [ClosedRange<Double>]
        ) throws {
            let start = ref.offset ?? 0
            guard start < origin + scene.duration, start + (ref.length ?? .infinity) > origin,
                (ref.gain ?? 1) * gain > 0
            else { return }
            guard PathGuard.isInside(assets.appendingPathComponent(ref.src), root: assets) else { return }
            let url = SceneAudio.url(ref, assets: assets)
            guard let info = SceneAudio.info(url), info.duration > 0 else {
                rendered?.missing.append(ref.src)
                return
            }
            let clip = AudioClip(ref, fileDuration: info.duration, sceneDuration: duration, speech: phrases)
            let lo = max(origin, clip.audibleStart), hi = min(origin + scene.duration, clip.audibleEnd)
            guard hi > lo else { return }
            var cursor = rendered == nil ? lo : origin
            while cursor < hi {
                try Task.checkCancellation()
                let stop = min(cursor + 180, origin + scene.duration)
                guard
                    let stem = SceneMix.windowStem(
                        ref, clip: clip, url: url, from: cursor, to: stop, isRef: isRef, gain: gain)
                else {
                    rendered?.missing.append(ref.src)
                    return
                }
                if stem.audio.peak > 0 {
                    record(stem, from: lo - origin, to: hi - origin)
                    if rendered != nil {
                        if stem.audio.count <= laneBudget {
                            rendered?.stems.append(stem)
                            laneBudget -= stem.audio.count
                        } else {
                            laneBudget = 0
                        }
                        for i in stem.audio.l.indices {
                            rendered?.mix.l[stem.start + i] += stem.audio.l[i]
                            rendered?.mix.r[stem.start + i] += stem.audio.r[i]
                        }
                    }
                    break
                }
                cursor = stop
            }
        }
        if rendered == nil {
            for entry in scene.resolvedAudibleClips() {
                try inspect(
                    entry.ref, origin: 0, duration: scene.duration, isRef: entry.isReference,
                    gain: entry.stemGain, phrases: [])
            }
        }
        for var ref in tracks {
            ref.gain = ref.gain ?? ProjectSound.roleGain(ref.role)
            try inspect(
                ref, origin: offset, duration: joinedDuration, isRef: false,
                gain: 1, phrases: ref.role == "voice" ? [] : speech)
        }
        return (rendered, summaries, !tracks.isEmpty)
    }
}
