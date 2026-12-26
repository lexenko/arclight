import ArclightCore
import SwiftUI

/// Describe delivered work separately from the author's own observations. A successful
/// tool result confirms what was prepared, never whether the author liked or heard it.
enum StudioProgress {
    private static let milestones: Set<String> = [
        "scene_create", "scene_apply", "scene_refit", "render_frames", "layout_check", "asset_write",
        "audio_listen", "sound_phrase", "sound_score", "sound_fit", "sound_sketch", "sound_import",
        "sound_morph", "sound_bridge", "sound_synth", "sound_generate", "mix_check", "review_cut",
        "export", "asset_import", "image_generate",
    ]

    static func recent(_ steps: [ChatItem]) -> [String] {
        var seen: Set<String> = []
        var lines: [String] = []
        for step in steps.reversed() where step.kind == .tool && step.ok == true {
            let tool = ChatToolNames.plain(step.tool ?? "")
            guard milestones.contains(tool) else { continue }
            let line = label(step, name: tool)
            if seen.insert(line).inserted { lines.append(line) }
            if lines.count == 3 { break }
        }
        return lines.reversed()
    }

    static func fields(_ item: ChatItem) -> JSONValue? {
        guard let input = item.input, input.utf8.count <= 32_768, input.first == "{" else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8))
    }

    static func progress(_ item: ChatItem) -> String? {
        switch ChatToolNames.plain(item.tool ?? "") {
        case "audio_listen":
            let input = fields(item)
            if input?["recast"] != nil { return "Comparing two instruments in the mix" }
            if input?["compare"] == .bool(true) { return "Comparing two mixes" }
            if input?["picture"] == .bool(true) { return "Preparing picture and sound together" }
            if input?["takes"] != nil || input?["take"] != nil { return "Preparing sound options" }
        case "sound_phrase":
            if fields(item)?["parts"]?.array?.allSatisfy({ $0["role"]?.string == "sfx" }) == true {
                return "Timing sound effects"
            }
        default: break
        }
        return nil
    }

    private static func label(_ item: ChatItem, name: String) -> String {
        switch name {
        case "scene_create", "scene_apply":
            // Large scene inputs may be elided. Use the actual save receipt.
            let line = item.text.prefix(240).prefix { !$0.isNewline }
            if let match = line.wholeMatch(of: #/saved .+ rev \d+ \((\d+) nodes, ([\d.]+)s\)/#),
                let duration = Double(match.2), duration > 0, let count = Int(match.1), count > 0
            {
                let subject = name == "scene_create" ? "Built" : "Updated"
                return "\(subject) \(Format.number(duration))s of picture · \(count) \(count == 1 ? "layer" : "layers")"
            }
        case "asset_write": return "Saved artwork"
        case "audio_listen":
            let input = fields(item)
            let paired =
                input?["picture"] == .bool(true) || item.text.contains("Judge these together")
                || item.text.contains("Frame labels give scene")
            if input?["recast"] != nil { return "Prepared two instruments for comparison" }
            if input?["compare"] == .bool(true) { return "Prepared two mixes for comparison" }
            if paired { return "Sent picture and sound for review" }
            if let count = input?["takes"]?.array?.count { return "Sent \(count) sound options for review" }
            if input?["scene"] != nil { return "Sent an audio excerpt for review" }
        case "sound_phrase":
            if let parts = fields(item)?["parts"]?.array, !parts.isEmpty {
                let events = parts.compactMap { $0["notes"]?.array?.count }
                let verb = parts.allSatisfy { $0["replace"] == .bool(true) } ? "Revised" : "Arranged"
                let summary = "\(verb) \(parts.count) \(parts.count == 1 ? "part" : "parts")"
                let count = events.reduce(0, +)
                if events.count == parts.count && count > 0 {
                    let unit = parts.allSatisfy { $0["role"]?.string == "music" } ? "note" : "event"
                    return "\(summary) · \(count) \(unit)\(count == 1 ? "" : "s")"
                }
                return summary
            }
        case "sound_sketch": return "Prepared two sound studies"
        case "render_frames":
            if let count = fields(item)?["times"]?.array?.count, count > 0 {
                return "Rendered \(count) \(count == 1 ? "frame" : "frames") for review"
            }
            return "Rendered a preview"
        case "layout_check":
            if let match = item.text.prefix(300).firstMatch(of: #/(\d+) frames at /#) {
                return "Checked layout across \(match.1) frames"
            }
        case "review_cut": return "Prepared a cut review"
        case "mix_check": return "Measured the mix"
        default: break
        }
        return ChatToolNames.action(item, live: false)
    }
}

struct ChatStudioUpdate: View {
    let plan: ChatPlan?
    let results: [String]
    var body: some View {
        if plan?.activeIndex != nil || !results.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if let step = plan?.current {
                    Text(step.title).font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    if let note = step.note, !note.isEmpty {
                        Text(note).font(UI.small).foregroundStyle(UI.label2)
                    }
                }
                ForEach(results.suffix(2), id: \.self) { result in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.success)
                        Text(result).font(UI.small).foregroundStyle(UI.label2)
                    }
                }
                if let plan, let index = plan.activeIndex,
                    let next = plan.steps.dropFirst(index + 1).first(where: { $0.status == .pending })
                {
                    Text("Next · " + next.title).font(UI.small).foregroundStyle(UI.dim)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                Capsule().fill(UI.ai.opacity(0.65)).frame(width: 2)
            }
        }
    }
}
