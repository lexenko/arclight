import Foundation

public struct ChatChoice: Codable, Equatable, Sendable {
    public enum Stage: String, Codable, CaseIterable, Sendable {
        case brief, look, storyboard, motion, sound

        public static let direction: [Stage] = [.brief, .look, .storyboard, .motion]

        public var label: String {
            switch self {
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
        public var visual: Visual?
        public var sound: Sound?

        public init(id: String, title: String, note: String? = nil, visual: Visual? = nil, sound: Sound? = nil) {
            self.id = id; self.title = title; self.note = note; self.visual = visual; self.sound = sound
        }
    }

    public struct Answer: Codable, Equatable, Sendable {
        public var picked: [String]
        public var comment: String
        public var typed: Bool

        public init(picked: [String] = [], comment: String = "", typed: Bool = false) {
            self.picked = picked; self.comment = comment; self.typed = typed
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
                    "type": "array", "items": ["type": "number"],
                    "description": "Beat timestamps in seconds (for storyboard strips)",
                ],
                "loop": [
                    "type": "boolean",
                    "description": "Play as a looping motion preview (use true for motion stage)",
                ],
            ],
            "required": ["scene"],
        ]
        let option: JSONValue = [
            "type": "object",
            "properties": [
                "id": ["type": "string"],
                "title": ["type": "string", "description": "2–4 words"],
                "note": ["type": "string"],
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
                "Ask a direction/sound stage card (brief, look, storyboard, motion, sound) and wait for the user's pick."
            ),
            "input_schema": [
                "type": "object",
                "properties": [
                    "stage": ["type": "string", "enum": .array(Stage.allCases.map { .string($0.rawValue) })],
                    "question": ["type": "string"],
                    "body": ["type": "string"],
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
            throw ChatChoiceError("stage must be one of brief, look, storyboard, motion, sound")
        }
        guard let q = input["question"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else {
            throw ChatChoiceError("question is required")
        }
        var options: [Option] = []
        for (i, o) in (input["options"]?.array ?? []).enumerated() {
            guard let title = o["title"]?.string, !title.isEmpty else {
                throw ChatChoiceError("option \(i): title is required")
            }
            let oid = o["id"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? String(UnicodeScalar(UInt8(65 + i % 26)))
            if options.contains(where: { $0.id == oid }) { throw ChatChoiceError("option ids must differ ('\(oid)')") }
            var visual: Visual?
            if let v = o["visual"]?.object {
                guard let scene = v["scene"]?.string, !scene.isEmpty else {
                    throw ChatChoiceError("option \(oid): visual needs a scene")
                }
                let hasExplicitTimes = v["times"]?.array != nil || v["time"]?.double != nil
                let times = v["times"]?.array?.compactMap(\.double) ?? v["time"]?.double.map { [$0] } ?? [0]
                let loop = v["loop"]?.bool ?? (stage == .motion && !hasExplicitTimes)
                visual = Visual(scene: scene, times: Array(times.prefix(8)), loop: loop)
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
            options.append(Option(id: oid, title: title, note: o["note"]?.string, visual: visual, sound: sound))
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
                + picked.map { "\($0.id) (“\($0.title)”)" }.joined(separator: " and ")
                + "."
        }
        if !comment.isEmpty { s += " Their comment: \(comment)" }
        return s
    }
}

public struct ChatChoiceError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = "ask_choice: " + s }
}
