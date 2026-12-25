import ArclightPrompts
import CryptoKit
import Foundation

extension ChatTranscript {
    public func visualBrief(in style: StyleProfile?) -> String {
        guard let style else { return visualBrief }
        let palette = style.palette.trimmingCharacters(in: .whitespacesAndNewlines)
        let avoid = style.avoid.joined(separator: ", ")
        var result = visualBrief
        if !palette.isEmpty { result += "\nProject palette: \(palette.prefix(500))" }
        if !avoid.isEmpty { result += "\nProject exclusions: \(avoid.prefix(500))" }
        return result
    }

    /// Keep the author's presentation, tool calls and private reasoning out of the second opinion.
    public var visualBrief: String {
        // Keep the assignment through retries and follow-ups while the card is withheld.
        // Presenting the revised card must not turn the retry button into the new brief.
        var notes: [String] = []
        var retryRequest: String?
        for item in items {
            if let hold = item.reviewHold { retryRequest = hold.dismissed ? nil : hold.retryRequest }
            if item.kind == .choice { retryRequest = nil }
            if item.kind == .user {
                if item.text == retryRequest { continue }
                if retryRequest == nil { notes.removeAll(keepingCapacity: true) }
                notes.append(String(item.text.prefix(3000)))
                continue
            }
            guard let choice = item.choice, let answer = choice.answer else { continue }
            if choice.stage == .brief, let body = choice.body, !answer.picked.isEmpty || answer.comment.isEmpty {
                notes.append(String(body.prefix(1600)))
            }
            if choice.stage == .world {
                let pickedWorlds = answer.picked.compactMap { id in choice.options.first { $0.id == id } }
                for world in pickedWorlds {
                    var summary = "World: \(world.title)"
                    if let tags = world.tags, !tags.isEmpty {
                        summary += " (\(tags.joined(separator: ", ")))"
                    }
                    if let note = world.note, !note.isEmpty { summary += " — \(note)" }
                    var refs: [String] = []
                    if let visual = world.visual {
                        let times = visual.times.map { String(format: "%g", $0) }.joined(separator: ", ")
                        refs.append("scene \(visual.scene) at \(times)s")
                    }
                    if let sound = world.sound {
                        refs.append("motif \(sound.clip.src)")
                    }
                    if !refs.isEmpty { summary += " [\(refs.joined(separator: " · "))]" }
                    notes.append(String(summary.prefix(800)))
                }
            }
            if !answer.comment.isEmpty { notes.append(String(answer.comment.prefix(800))) }
            for note in answer.frameNotes ?? [] {
                notes.append("Option \(note.optionID), frame \(note.beat + 1): \(note.text.prefix(300))")
            }
        }
        let brief = notes.joined(separator: "\n")
        guard brief.count > 5000 else { return brief }
        // Keep the opening premise as well as the most recent frame corrections.
        return String(brief.prefix(2498)) + "\n…\n" + brief.suffix(2499)
    }
}

struct VisualReview {
    // A reading alone never consumes a correction.
    static let maxCorrections = 3

    struct Finding: Codable {
        let frame: Int
        let problem: String
    }
    struct Assessment: Codable {
        let reject: Bool
        let evidence: String

        static let schema: JSONValue = [
            "type": "object", "additionalProperties": false, "required": ["reject", "evidence"],
            "properties": ["reject": ["type": "boolean"], "evidence": ["type": "string"]],
        ]
    }

    // A legible highlight can still be an interchangeable genre convention.
    struct Palette: Codable {
        let convention: String
        let swap: String
        let stock: Bool
        let evidence: String
        let prescription: String

        static let schema: JSONValue = [
            "type": "object", "additionalProperties": false,
            "required": ["convention", "swap", "stock", "evidence", "prescription"],
            "properties": [
                "convention": ["type": "string"], "swap": ["type": "string"],
                "stock": ["type": "boolean"], "prescription": ["type": "string"], "evidence": ["type": "string"],
            ],
        ]
    }

    struct Inspection: Codable {
        let frame: Int
        let anatomy: Assessment
        let drawing: Assessment
        let colour: Assessment
        let palette: Palette?
    }
    struct Verdict: Codable {
        let inspections: [Inspection]
        let findings: [Finding]
    }

    // Reserve a separate inspection for each image. Plot notes cannot consume the drawing review.
    static let craft = Prompt.text("Runtime/Orchestration/Review/craft")

    static let paletteCheck = Prompt.text("Runtime/Orchestration/Review/palette")

    // A fresh viewer reports what they saw. Only the independent inspection can request changes.
    let readingPrompt: String
    // A single sequence has one narrative, regardless of how many frames it contains.
    var readingSchema: JSONValue {
        let count = JSONValue.number(Double(frames.count))
        let details: JSONValue = [
            "type": "array", "items": ["type": "string"], "minItems": count, "maxItems": count,
        ]
        if choice.options.count == 1 {
            return [
                "type": "object", "additionalProperties": false, "required": ["details", "sequence"],
                "properties": ["details": details, "sequence": ["type": "string"]],
            ]
        }
        return [
            "type": "object", "additionalProperties": false, "required": ["details", "readings"],
            "properties": ["details": details, "readings": ["type": "array", "items": ["type": "string"]]],
        ]
    }

    func reading(_ result: String) throws -> [String] {
        struct Response: Decodable {
            let details: [String]?
            let sequence: String?
            let readings: [String]?
        }
        let response = try JSONDecoder().decode(Response.self, from: Data(result.utf8))
        let values: [String]
        if let sequence = response.sequence, response.readings == nil, choice.options.count == 1 {
            values = [sequence]
        } else if let readings = response.readings, response.sequence == nil {
            values = readings
        } else {
            throw Failure.invalid
        }
        let descriptions = try values.map {
            let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw Failure.invalid }
            return String(value.prefix(450))
        }
        // Some readers describe each frame. Only a complete set can be grouped without guessing.
        let grouped = descriptions.count == choice.options.count
        guard grouped || descriptions.count == frames.count else { throw Failure.invalid }
        // Older readers only return the narrative. Never associate partial details with the wrong shot.
        let details = response.details ?? []
        var start = 0
        return choice.options.compactMap(\.visual).enumerated().map { index, visual in
            let end = start + visual.times.count
            defer { start = end }
            let narrative = grouped ? descriptions[index] : descriptions[start..<end].joined(separator: " → ")
            guard details.count == frames.count else { return narrative }
            let observations = (start..<end).compactMap { i -> String? in
                let detail = details[i].trimmingCharacters(in: .whitespacesAndNewlines)
                return detail.isEmpty ? nil : "Image \(i + 1) detail: \(detail.prefix(240))"
            }
            return (observations + [narrative]).joined(separator: "\n")
        }
    }

    static let storyReview = Prompt.text("Runtime/Orchestration/Review/story")

    static let rubric = Prompt.text("Runtime/Orchestration/Review/rubric")

    func inspectionPrompt(reading: [String]?, previous: [String]) throws -> String {
        var result = prompt
        if let reading {
            let json = String(decoding: try JSONEncoder().encode(reading), as: UTF8.self)
            result += "\n" + Prompt.text("Runtime/Orchestration/Review/compare", ["observations": json])
        }
        if !previous.isEmpty {
            let notes = previous.map { String($0.prefix(1800)) }
            let json = String(decoding: try JSONEncoder().encode(notes), as: UTF8.self)
            result += "\n" + Prompt.text("Runtime/Orchestration/Review/previous", ["observations": json])
        }
        return result
    }

    var schema: JSONValue {
        var checks: [String: JSONValue] = [
            "frame": ["type": "integer"], "anatomy": Assessment.schema,
            "drawing": Assessment.schema, "colour": Assessment.schema,
        ]
        if choice.stage == .look { checks["palette"] = Palette.schema }
        let fields: [String: JSONValue] = [
            "inspections": [
                "type": "array",
                "items": [
                    "type": "object", "additionalProperties": false,
                    "required": .array(checks.keys.sorted().map { .string($0) }), "properties": .object(checks),
                ],
            ],
            "findings": [
                "type": "array",
                "items": [
                    "type": "object", "additionalProperties": false, "required": ["frame", "problem"],
                    "properties": ["frame": ["type": "integer"], "problem": ["type": "string"]],
                ],
            ],
        ]
        return [
            "type": "object", "additionalProperties": false,
            "required": .array(fields.keys.sorted().map { .string($0) }), "properties": .object(fields),
        ]
    }

    let choice: ChatChoice
    let frames: [(scene: String, time: Double)]
    let prompt: String
    private let visibleBrief: String
    enum Failure: Error { case invalid, stale }

    init?(_ choice: ChatChoice, brief: String) {
        guard choice.stage == .look || choice.stage == .storyboard,
            !choice.options.isEmpty,
            choice.options.allSatisfy({ $0.visual != nil && (choice.stage == .look || $0.visual?.loop == false) })
        else { return nil }
        self.choice = choice
        var samples: [(String, Double)] = []
        var groups: [String] = []
        var motionGroups: [String] = []
        for visual in choice.options.compactMap(\.visual) {
            let start = samples.count + 1
            samples += visual.times.map { (visual.scene, $0) }
            let range = "\(start)–\(samples.count)"
            groups.append(range)
            if visual.loop { motionGroups.append(range) }
        }
        guard !samples.isEmpty, samples.count <= ContactSheet.maxFrames else { return nil }
        frames = samples
        let kind = choice.stage == .look ? "Alternative looks" : "Storyboard sequences"
        visibleBrief = brief
        let palette = choice.stage == .look ? Self.paletteCheck + "\n" : ""
        let groupOrder = "\(kind), image groups: \(groups.joined(separator: ", ")).\n"
        let movement = motionGroups.isEmpty ? "" : "Motion samples in order: \(motionGroups.joined(separator: ", ")).\n"
        let instruction =
            groups.count == 1
            ? Prompt.text("Runtime/Orchestration/Review/single", ["count": String(samples.count)])
            : Prompt.text("Runtime/Orchestration/Review/multiple", ["count": String(groups.count)])
        let opening =
            choice.stage == .storyboard
            ? Prompt.text("Runtime/Orchestration/Review/opening") + " "
            : ""
        readingPrompt =
            groupOrder + movement
            + Prompt.text("Runtime/Orchestration/Review/reading", ["opening": opening, "instruction": instruction])
        let motion =
            motionGroups.isEmpty
            ? ""
            : Prompt.text("Runtime/Orchestration/Review/motion") + "\n"
        let focus =
            choice.stage == .storyboard
            ? Self.storyReview
            : Prompt.text("Runtime/Orchestration/Review/look")
        prompt = Prompt.text(
            "Runtime/Orchestration/Review/inspection",
            [
                "craft": Self.craft, "palette": palette, "groupOrder": groupOrder, "movement": movement,
                "motion": motion, "focus": focus, "rubric": Self.rubric, "brief": brief,
            ])
    }

    func render(project: URL, directory: URL) throws -> (revisions: [String: Int], fingerprint: Data) {
        var digest = SHA256()
        let store = try ProjectStore(url: project)
        let renderer = try Renderer()
        var revisions: [String: Int] = [:]
        for (i, sample) in frames.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                let scene = try store.scene(sample.scene)
                revisions[scene.id] = scene.rev
                let (w, h) = store.project.size(for: scene)
                let image = try renderer.image(
                    scene: scene, project: store.project, assets: store.assetsURL,
                    time: sample.time, scale: min(1, 1024 / Double(max(w, h))))
                guard let data = ContactSheet.jpeg(image, quality: 0.91) else { throw Failure.invalid }
                digest.update(data: data)
                try data.write(to: directory.appendingPathComponent("\(i).jpg"))
            }
        }
        return (revisions, Data(digest.finalize()))
    }

    struct Revision {
        let feedback: String
        let prompt: String
    }

    func revision(_ result: String) throws -> Revision? {
        let verdict = try JSONDecoder().decode(Verdict.self, from: Data(result.utf8))
        var observations: [String] = []
        guard verdict.inspections.count == frames.count else { throw Failure.invalid }
        for (index, check) in verdict.inspections.enumerated() {
            guard check.frame == index + 1 else { throw Failure.invalid }
            let sample = frames[index]
            for (field, value) in [("anatomy", check.anatomy), ("drawing", check.drawing), ("colour", check.colour)] {
                let detail = value.evidence.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !detail.isEmpty else { throw Failure.invalid }
                if value.reject {
                    observations.append("\(sample.scene) at \(sample.time)s (\(field)): \(detail.prefix(240))")
                }
            }
            if choice.stage == .look {
                guard let palette = check.palette else { throw Failure.invalid }
                let convention = palette.convention.trimmingCharacters(in: .whitespacesAndNewlines)
                let swap = palette.swap.trimmingCharacters(in: .whitespacesAndNewlines)
                let evidence = palette.evidence.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !convention.isEmpty, !swap.isEmpty, !evidence.isEmpty else { throw Failure.invalid }
                let quote = palette.prescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if palette.stock && (quote.isEmpty || !visibleBrief.contains(quote)) {
                    observations.append(
                        "\(sample.scene) at \(sample.time)s (stock palette): \(evidence.prefix(200)) \(swap.prefix(200))"
                    )
                }
            }
        }
        observations += try verdict.findings.prefix(3).map { finding -> String in
            guard finding.frame > 0, finding.frame <= frames.count,
                !finding.problem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw Failure.invalid }
            let sample = frames[finding.frame - 1]
            return "\(sample.scene) at \(sample.time)s: \(finding.problem.prefix(300))"
        }
        guard !observations.isEmpty else { return nil }
        let data = try JSONEncoder().encode(observations)
        let prompt = Prompt.text(
            "Runtime/Orchestration/Review/revise",
            ["stage": choice.stage.rawValue, "observations": String(decoding: data, as: UTF8.self)])
        return Revision(feedback: observations.joined(separator: "\n"), prompt: prompt)
    }
}
