import Foundation

public struct ChatPlan: Codable, Equatable, Sendable {
    public enum Status: String, Codable, CaseIterable, Sendable { case pending, active, done, skipped }

    public struct Step: Codable, Equatable, Identifiable, Sendable {
        public var title: String
        public var status: Status
        public var note: String?
        public var id: String { title }

        public init(title: String, status: Status = .pending, note: String? = nil) {
            self.title = title; self.status = status; self.note = note
        }
    }

    public var goal: String
    public var steps: [Step]
    public var waiting: Bool = false

    public init(goal: String, steps: [Step], waiting: Bool = false) {
        self.goal = goal; self.steps = steps; self.waiting = waiting
    }

    enum CodingKeys: String, CodingKey { case goal, steps, waiting }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goal = try c.decodeIfPresent(String.self, forKey: .goal) ?? ""
        steps = try c.decodeIfPresent([Step].self, forKey: .steps) ?? []
        waiting = try c.decodeIfPresent(Bool.self, forKey: .waiting) ?? false
    }

    public var doneCount: Int { steps.filter { $0.status == .done || $0.status == .skipped }.count }
    public var activeIndex: Int? { steps.firstIndex { $0.status == .active } }
    public var isComplete: Bool { !steps.isEmpty && doneCount == steps.count }

    public var fraction: Double {
        guard !steps.isEmpty else { return 0 }
        return (Double(doneCount) + (activeIndex == nil ? 0 : 0.5)) / Double(steps.count)
    }

    public var current: Step? {
        activeIndex.map { steps[$0] } ?? steps.first { $0.status == .pending }
    }

    public static let toolName = "update_plan"

    public static var tool: JSONValue {
        [
            "name": .string(toolName),
            "description": .string(
                "Update the chat progress checklist (required for multi-step jobs; send full step list each call, one in_progress)."
            ),
            "input_schema": [
                "type": "object",
                "properties": [
                    "goal": ["type": "string", "description": "Short job goal"],
                    "steps": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "title": ["type": "string", "description": "2–6 words"],
                                "status": [
                                    "type": "string", "enum": .array(Status.allCases.map { .string($0.rawValue) }),
                                ],
                                "note": ["type": "string", "description": "Optional note"],
                            ],
                            "required": ["title", "status"],
                        ],
                    ],
                ],
                "required": ["goal", "steps"],
            ],
            "eager_input_streaming": true,
        ]
    }

    public static func parse(_ input: [String: JSONValue]) throws -> ChatPlan {
        let goal = input["goal"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var steps: [Step] = []
        for (i, s) in (input["steps"]?.array ?? []).enumerated() {
            guard let t = s["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else {
                throw ChatPlanError("step \(i + 1) needs a title")
            }
            let status = s["status"]?.string.flatMap(Status.init(rawValue:)) ?? .pending
            let title = steps.contains { $0.title == t } ? "\(t) (\(i + 1))" : t
            steps.append(Step(title: title, status: status, note: s["note"]?.string))
        }
        guard !steps.isEmpty else { throw ChatPlanError("give at least one step") }
        if steps.count > 15 { throw ChatPlanError("at most 15 steps") }
        return ChatPlan(goal: goal, steps: steps)
    }

    public static let ack = "Shown to the user. Keep working; call update_plan again when a step starts or ends."
}

public struct ChatPlanError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = "update_plan: " + s }
}
