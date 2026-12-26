import ArclightPrompts
import Foundation

extension DirectorReview {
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
        let fields = DirectorVerdict.Checks.CodingKeys.allCases.map(\.rawValue)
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
                    "required": .array(fields.map(JSONValue.string)),
                    "properties": .object(Dictionary(uniqueKeysWithValues: fields.map { ($0, checkSchema) })),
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
}
