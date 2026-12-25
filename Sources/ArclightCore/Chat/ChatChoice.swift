import ArclightPrompts
import Foundation

public struct ChatChoice: Codable, Equatable, Sendable {
    public enum Stage: String, Codable, CaseIterable, Sendable {
        case world, brief, look, storyboard, motion, sound

        public static let direction: [Stage] = [.world, .look, .storyboard, .motion]

        public var label: String {
            switch self {
            case .world: return "Worlds"
            case .brief: return "Brief"
            case .look: return "Look"
            case .storyboard: return "Storyboard"
            case .motion: return "Motion feel"
            case .sound: return "Sound"
            }
        }
    }

    public struct Visual: Codable, Equatable, Sendable {
        public var scene: String
        public var times: [Double]
        public var loop: Bool

        public init(scene: String, times: [Double] = [0], loop: Bool = false) {
            self.scene = scene; self.times = times; self.loop = loop
        }

        public static let loopFPS: Double = 15

        // The 40-frame cache cap reduces sampling density, never the duration of the shot.
        public static func loopIndex(elapsed: Double, duration: Double, count: Int) -> Int {
            guard count > 1, elapsed.isFinite, elapsed > 0 else { return 0 }
            let period = max(0.1, duration)
            let phase = elapsed.truncatingRemainder(dividingBy: period) / period
            return min(count - 1, Int(phase * Double(count)))
        }

        public static func loopTimes(duration: Double) -> [Double] {
            let d = max(0.1, duration)
            let n = Int(max(2, min(40, (d * loopFPS).rounded())))
            return (0..<n).map { Double($0) * d / Double(n) }
        }
    }

    public struct Sound: Codable, Equatable, Sendable {
        public var clip: AudioRef
        public var scene: String?
        public var replace: [String]?
        public init(clip: AudioRef, scene: String? = nil, replace: [String]? = nil) {
            self.clip = clip; self.scene = scene; self.replace = replace
        }
    }

    public struct Option: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var note: String?
        public var tags: [String]?
        public var visual: Visual?
        public var sound: Sound?

        public init(
            id: String, title: String, note: String? = nil, tags: [String]? = nil, visual: Visual? = nil,
            sound: Sound? = nil
        ) {
            self.id = id; self.title = title; self.note = note; self.tags = tags; self.visual = visual
            self.sound = sound
        }
    }

    /// A visual's position in the choice, independent of whether the user picked that option.
    public struct FrameNote: Codable, Equatable, Sendable {
        public let optionID: String
        public let beat: Int
        public let text: String

        public init(optionID: String, beat: Int, text: String) {
            self.optionID = optionID
            self.beat = beat
            self.text = text
        }
    }

    public struct Answer: Codable, Equatable, Sendable {
        public var picked: [String]
        public var comment: String
        public var typed: Bool
        public var frameNotes: [FrameNote]?

        public init(picked: [String] = [], comment: String = "", typed: Bool = false, frameNotes: [FrameNote] = []) {
            self.picked = picked; self.comment = comment; self.typed = typed
            self.frameNotes = frameNotes.isEmpty ? nil : frameNotes
        }
    }

    public var id: String
    public var stage: Stage
    public var question: String
    public var body: String?
    public var options: [Option]
    public var multiple: Bool
    public var answer: Answer?

    public init(
        id: String, stage: Stage, question: String, body: String? = nil, options: [Option] = [],
        multiple: Bool = false, answer: Answer? = nil
    ) {
        self.id = id; self.stage = stage; self.question = question; self.body = body; self.options = options
        self.multiple = multiple; self.answer = answer
    }

    public static let toolName = "ask_choice"

    public static var tool: JSONValue {
        let visual: JSONValue = [
            "type": "object",
            "properties": [
                "scene": ["type": "string"],
                "time": ["type": "number", "description": "Still timestamp in seconds (for look)"],
                "times": [
                    "type": "array", "items": ["type": "number"], "minItems": 1,
                    "description": "Up to 8 beat timestamps in seconds. Render them together in order before asking.",
                ],
                "loop": [
                    "type": "boolean",
                    "description":
                        "Play a preview. For a moving Look also supply three ordered times for review. Use loop:true for motion stage.",
                ],
            ],
            "required": ["scene"],
        ]
        let option: JSONValue = [
            "type": "object",
            "properties": [
                "id": ["type": "string", "description": "Short badge shown next to the title, e.g. A or B"],
                "title": ["type": "string", "description": "2–4 words"],
                "note": [
                    "type": "string",
                    "description":
                        "One single-line sentence (<=180 chars, no newlines; required for world stage) naming what the viewer sees and hears at the turning point.",
                ],
                "tags": [
                    "type": "array", "items": ["type": "string"], "maxItems": 5,
                    "description":
                        "2–4 short feel chips (required for world pitches: place/light, pace, music, emotional arc).",
                ],
                "visual": visual,
                "sound": [
                    "type": "object",
                    "properties": [
                        "src": ["type": "string"],
                        "scene": ["type": "string"],
                        "at": ["type": "number"],
                        "replace": ["type": "array", "items": ["type": "string"]],
                        "gain": ["type": "number"], "trim": ["type": "number"], "length": ["type": "number"],
                        "fadeIn": ["type": "number"], "fadeOut": ["type": "number"], "pitch": ["type": "number"],
                        "lowpass": ["type": "number"], "highpass": ["type": "number"], "reverb": ["type": "number"],
                        "space": ["type": "string"], "rate": ["type": "number"], "pan": ["type": "number"],
                    ],
                    "required": ["src"],
                ],
            ],
            "required": ["id", "title"],
        ]
        return [
            "name": .string(toolName),
            "description": .string(
                Prompt.text("Runtime/Tools/choice")
            ),
            "input_schema": [
                "type": "object",
                "properties": [
                    "stage": ["type": "string", "enum": .array(Stage.allCases.map { .string($0.rawValue) })],
                    "question": ["type": "string"],
                    "body": [
                        "type": "string",
                        "description":
                            "For a brief, use three short paragraphs with bold labels for concept, story beats and delivery specs in the user's language. Omit for world stage.",
                    ],
                    "options": ["type": "array", "items": option],
                    "multiple": ["type": "boolean"],
                ],
                "required": ["stage", "question"],
            ],
            "eager_input_streaming": true,
        ]
    }

    public static func parse(id: String, input: [String: JSONValue]) throws -> ChatChoice {
        guard let s = input["stage"]?.string, let stage = Stage(rawValue: s) else {
            throw ChatChoiceError("stage must be one of world, brief, look, storyboard, motion, sound")
        }
        guard let q = input["question"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else {
            throw ChatChoiceError("question is required")
        }
        if stage == .world, let body = input["body"]?.string,
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            throw ChatChoiceError("world pitches must not include body prose")
        }
        var options: [Option] = []
        for (i, o) in (input["options"]?.array ?? []).enumerated() {
            guard let title = o["title"]?.string, !title.isEmpty else {
                throw ChatChoiceError("option \(i): title is required")
            }
            let oid = o["id"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? String(UnicodeScalar(UInt8(65 + i % 26)))
            if options.contains(where: { $0.id == oid }) { throw ChatChoiceError("option ids must differ ('\(oid)')") }
            var visual: Visual?
            if let value = o["visual"] {
                guard let v = value.object else { throw ChatChoiceError("option \(oid): invalid visual") }
                guard let scene = v["scene"]?.string, !scene.isEmpty else {
                    throw ChatChoiceError("option \(oid): visual needs a scene")
                }
                let hasExplicitTimes = v["times"] != nil || v["time"] != nil
                let frames = v["times"].map { $0.array ?? [] } ?? [v["time"] ?? 0]
                let times = frames.compactMap(\.double)
                guard !times.isEmpty, times.count == frames.count, times.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                    throw ChatChoiceError("option \(oid): provide one or more nonnegative times in seconds")
                }
                let loop = v["loop"]?.bool ?? (stage == .motion && !hasExplicitTimes)
                guard times.count <= 8 else { throw ChatChoiceError("option \(oid): supply at most 8 times per strip") }
                if stage == .look && loop {
                    guard times.count == 3, times[0] < times[1], times[1] < times[2] else {
                        throw ChatChoiceError(
                            "option \(oid): for a moving Look supply three increasing times for setup, action and result"
                        )
                    }
                }
                visual = Visual(scene: scene, times: times, loop: loop)
            }
            var sound: Sound?
            if var so = o["sound"]?.object {
                guard let src = so["src"]?.string, !src.isEmpty else {
                    throw ChatChoiceError("option \(oid): sound needs src (a file in assets/)")
                }
                let scene = so["scene"]?.string
                let replace = so["replace"]?.array?.compactMap(\.string)
                if let at = so["at"] { so["offset"] = at }
                for k in ["scene", "replace", "at"] { so[k] = nil }
                guard let clip = try? JSONValue.object(so).decoded(as: AudioRef.self) else {
                    throw ChatChoiceError("option \(oid): sound fields must be numbers (gain, pitch, lowpass…)")
                }
                sound = Sound(clip: clip, scene: scene, replace: replace)
            }
            let rawTags = o["tags"]?.array?.compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if stage == .world {
                guard let rawTags, (2...4).contains(rawTags.count) else {
                    throw ChatChoiceError("option \(oid): world pitches require 2–4 concise feel tags")
                }
                let trimmedNote = o["note"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !trimmedNote.isEmpty, trimmedNote.count <= 180, !trimmedNote.contains("\n"),
                    !trimmedNote.contains("\r")
                else {
                    throw ChatChoiceError(
                        "option \(oid): world pitches require one single-line note (<= 180 chars, no newlines)")
                }
                guard let visual else {
                    throw ChatChoiceError("option \(oid): world pitches require a still mood strip visual")
                }
                guard !visual.loop else {
                    throw ChatChoiceError("option \(oid): world pitches use still mood strips (loop: false), not loops")
                }
                guard (1...3).contains(visual.times.count),
                    zip(visual.times, visual.times.dropFirst()).allSatisfy(<)
                else {
                    throw ChatChoiceError("option \(oid): world visual requires 1–3 increasing times in seconds")
                }
                guard let sound else {
                    throw ChatChoiceError("option \(oid): world pitches require a sound motif (src in assets/)")
                }
                let src = sound.clip.src.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !src.isEmpty, !src.hasPrefix("/"), !src.hasPrefix("."), !src.contains(".."),
                    !src.contains("://")
                else {
                    throw ChatChoiceError("option \(oid): world sound src must be a relative file in assets/")
                }
            }
            let tags = rawTags.flatMap { $0.isEmpty ? nil : Array($0.prefix(5)) }
            let note =
                stage == .world
                ? o["note"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                : o["note"]?.string
            options.append(
                Option(id: oid, title: title, note: note, tags: tags, visual: visual, sound: sound))
        }
        if stage == .world, !(2...3).contains(options.count) {
            throw ChatChoiceError("world pitches require 2 or 3 distinct options")
        }
        if stage == .storyboard, options.isEmpty || options.contains(where: { $0.visual?.loop != false }) {
            throw ChatChoiceError("each storyboard needs a visual with still times")
        }
        if stage == .look, options.contains(where: { $0.visual?.loop == true }) {
            guard options.allSatisfy({ $0.visual != nil }),
                options.compactMap(\.visual).reduce(0, { $0 + $1.times.count }) <= ContactSheet.maxFrames
            else {
                throw ChatChoiceError(
                    "moving Looks need a visual per option and at most \(ContactSheet.maxFrames) review frames in total"
                )
            }
        }
        if stage == .sound, !options.isEmpty, options.contains(where: { $0.sound == nil }) {
            throw ChatChoiceError("at the sound stage every option needs a sound to play")
        }
        if options.count > 6 { throw ChatChoiceError("at most 6 options") }
        return ChatChoice(
            id: id, stage: stage, question: q, body: input["body"]?.string, options: options,
            multiple: input["multiple"]?.bool ?? false)
    }

    public func resultText(_ a: Answer) -> String {
        let comment = a.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (a.frameNotes ?? []).compactMap { note -> String? in
            guard stage == .storyboard, let option = options.first(where: { $0.id == note.optionID }),
                let visual = option.visual, !visual.loop, visual.times.indices.contains(note.beat)
            else { return nil }
            let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let target = "\(option.id) (“\(option.title)”) · scene \(visual.scene)"
            return "- \(target) · frame \(note.beat + 1) · t=\(visual.times[note.beat])s — \(text)"
        }
        if !notes.isEmpty {
            var lines = [
                Prompt.text("Runtime/Orchestration/feedback", ["stage": stage.label])
            ]
            if options.count > 1, !a.picked.isEmpty {
                lines.append("Preferred options: \(a.picked.joined(separator: ", ")).")
            }
            if !comment.isEmpty { lines.append("Overall feedback: \(comment)") }
            return (lines + notes).joined(separator: "\n")
        }
        if a.typed { return "\(stage.label): the user answered in their own words: \(comment)" }
        if options.isEmpty {
            return comment.isEmpty
                ? "\(stage.label): the user confirmed it as is."
                : "\(stage.label): the user wants changes: \(comment)"
        }
        let picked = a.picked.compactMap { id in options.first { $0.id == id } }
        var s: String
        if picked.isEmpty {
            s = "\(stage.label): the user picked none of the options."
        } else {
            s =
                "\(stage.label): the user picked "
                + picked.map { option in
                    let title = "\(option.id) (“\(option.title)”)"
                    if stage == .world {
                        var parts = [title]
                        if let tags = option.tags, !tags.isEmpty {
                            parts.append("[\(tags.joined(separator: " · "))]")
                        }
                        if let note = option.note, !note.isEmpty { parts.append("— \(note)") }
                        var refs: [String] = []
                        if let visual = option.visual {
                            let times = visual.times.map { String(format: "%g", $0) }.joined(separator: ", ")
                            refs.append("scene \(visual.scene) at \(times)s")
                        }
                        if let sound = option.sound {
                            refs.append("motif \(sound.clip.src)")
                        }
                        if !refs.isEmpty { parts.append("[\(refs.joined(separator: " · "))]") }
                        return parts.joined(separator: " ")
                    }
                    guard stage == .look, let visual = option.visual, let time = visual.times.first else {
                        return title
                    }
                    if visual.loop { return "\(title) [scene \(visual.scene), motion at \(visual.times)s]" }
                    return "\(title) [scene \(visual.scene), t=\(time)s]"
                }.joined(separator: " and ")
                + "."
        }
        if stage == .world, picked.isEmpty {
            // A fresh session also needs to know which ideas were already offered.
            let prior = options.map { [$0.title, $0.note].compactMap { $0 }.joined(separator: " — ") }
            if let data = try? JSONEncoder().encode(prior) {
                s += " Earlier options (unselected, context only): " + String(decoding: data, as: UTF8.self)
            }
        }
        if stage == .world, !picked.isEmpty {
            s += " " + Prompt.text("Runtime/Orchestration/world-selection")
        }
        if stage == .look, picked.contains(where: { $0.visual != nil }) {
            s +=
                " " + Prompt.text("Runtime/Orchestration/selection")
        }
        if !comment.isEmpty { s += " Their comment: \(comment)" }
        return s
    }
}

public struct ChatChoiceError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = "ask_choice: " + s }
}
