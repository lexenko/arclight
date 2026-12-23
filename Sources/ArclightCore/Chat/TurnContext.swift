import ArclightPrompts
import Foundation

/// Keep editor selection live. Only a successful send to the same conversation
/// establishes a baseline for omitting the larger project sections.
public struct TurnContext: Equatable, Sendable {
    private var sections: [String: String]
    private var editor: String

    public init(
        editorNote: String?, projectNotes: String?, style: String?, sound: String?, direction: String,
        creativeDirection: String? = nil
    ) {
        editor = editorNote ?? ""
        sections = ["direction": direction]
        sections["project_notes"] = projectNotes
        sections["visual_style"] = style
        sections["creative_direction"] = creativeDirection
        sections["sound"] = sound
        // Only split at tags produced by the editor, never parse the script as markup.
        if let start = editor.range(of: "\n<scene_continuity>") {
            let body = String(editor[start.upperBound...])
            editor = String(editor[..<start.lowerBound])
            if let script = body.range(of: "\n<project_script>") {
                sections["project_script"] = String(body[script.lowerBound...].dropFirst())
                sections["scene_continuity"] = "<scene_continuity>" + body[..<script.lowerBound]
            } else {
                sections["scene_continuity"] = "<scene_continuity>" + body
            }
        }
    }

    public func prompt(after previous: Self?) -> String {
        var result = editor.isEmpty ? [] : [editor]
        for key in [
            "scene_continuity", "project_script", "project_notes", "visual_style", "direction", "creative_direction",
            "sound",
        ] {
            if let section = sections[key] {
                if previous?.sections[key] != section { result.append(section) }
            } else if previous?.sections[key] != nil {
                result.append(Prompt.text("Runtime/Orchestration/clear", ["key": key]))
            }
        }
        return result.joined(separator: "\n")
    }
}
