import ArclightCore
import Foundation

extension MCPServer {
    func soundFitTool() -> Tool {
        Tool(
            name: "sound_fit",
            description:
                "Cut included recordings to visible motion as one editable sound. keys and trace are the two bundled gesture banks (not listed by sound_search): keys for typing (prefer node for a char reveal to follow layer edits, cursor for a stepped caret or mask, times for manual scene timings), trace for continuous fine friction over a drawn stroke (at + duration). Audition the raw banks with audio_listen {take:\"keys\"} or {take:\"trace\"}. The five searchable motion-* recordings are available via sound_import {sound:\"motion-*\"} or sound_phrase {voice:\"motion-*\"}. Refit after changing timing.",
            schema: schema(
                [
                    "scene": prop("string"), "id": prop("string", "New sound id"),
                    "gesture": prop("string", extra: ["enum": ["keys", "trace"]]),
                    "node": prop("string", "Text layer with forward char reveal"),
                    "cursor": prop(
                        "string",
                        "Stepped caret or mask layer. Each changed x key after the resting pose is one contact."),
                    "times": prop(
                        "array", "Sorted scene seconds, including pauses",
                        extra: ["items": ["type": "number"], "maxItems": 512]),
                    "at": prop("number", "Start of trace"), "duration": prop("number", "0.1–15s"),
                    "level": prop(
                        "number",
                        "Optional dB vs voice or music. Omit first for supporting detail. Defaults to −18 for keys, −13 for trace."
                    ), "pan": Self.placeProps["pan"]!,
                ], required: ["gesture", "scene"])
        ) { [unowned self] a in
            let store = try requireStore()
            let scene = try store.scene(a.str("scene"))
            let gesture = try a.str("gesture")
            if let id = a["id"]?.string, scene.sound(id) != nil {
                throw ToolError(
                    "That sound id is already in use. Choose another id and compare before removing the old clip.")
            }
            let at: Double, audio: Stereo
            switch gesture {
            case "keys":
                let times: [Double]
                guard ["node", "cursor", "times"].filter({ a[$0] != nil }).count == 1 else {
                    throw ToolError("Give exactly one of node, cursor or times.")
                }
                if let id = a["cursor"]?.string, let n = scene.node(id) {
                    times = GestureEdit.cursorContacts(n, in: scene, project: store.project)
                } else if let node = a["node"]?.string, let n = scene.node(node) {
                    times = GestureEdit.contacts(n, in: scene, project: store.project)
                } else if let raw = a["times"]?.array {
                    times = try raw.map { value in
                        guard let t = value.double else { throw ToolError("Each key needs a time in seconds.") }
                        return t
                    }
                } else {
                    throw ToolError("Supply an existing text or cursor layer, or explicit key times.")
                }
                guard let first = times.first, times.allSatisfy({ (0..<scene.duration).contains($0) }) else {
                    throw ToolError("No valid contacts. Supply actual visible key times in this scene.")
                }
                at = first
                audio = try GestureEdit.keys(times)
            case "trace":
                guard let start = a["at"]?.double, let duration = a["duration"]?.double,
                    start >= 0, start + duration <= scene.duration + 0.0001
                else { throw ToolError("Match at and duration to the stroke inside the scene.") }
                at = start
                audio = try GestureEdit.trace(duration)
            default: throw ToolError("Choose keys or trace.")
            }
            var placement: [String: JSONValue] = [
                "scene": .string(scene.id), "at": .number(at), "role": "sfx",
                "level": a["level"] ?? .number(gesture == "keys" ? -18 : -13),
            ]
            if gesture == "keys" { placement["follow"] = a["cursor"] ?? a["node"] }
            placement["id"] = a["id"]
            placement["pan"] = a["pan"]
            let file = try SoundPhrase.printAsset(audio, id: "gesture-" + gesture, store: store)
            return text(
                ([file] + (try place(file, placement, store: store, defaultAs: "sound"))).joined(separator: "\n"))
        }
    }
}
