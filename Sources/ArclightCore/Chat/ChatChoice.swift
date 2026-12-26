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
}

public struct ChatChoiceError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = "ask_choice: " + s }
}
