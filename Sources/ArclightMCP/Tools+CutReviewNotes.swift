import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    /// Suggest a reversible audition when a separate line starts in the closing
    /// passage. Leave held chords, the reference track and the underlying cue alone.
    static func endingComparison(_ scene: Scene, stems: [SceneMix.Stem], canListen: Bool) -> String? {
        guard scene.duration >= 8, scene.duration <= 180 else { return nil }
        let start = scene.duration - 7
        let boundary = max(start + 1, scene.duration * 0.75)
        var candidates = [String]()
        var earlierScore = false
        for stem in stems where stem.ref.role == "music" {
            let ref = stem.ref
            let begin = Double(stem.start) / Stereo.rate
            let end = Double(stem.range.upperBound) / Stereo.rate
            guard end > boundary else { continue }
            // A phrase printed from scene zero can contain a long silent lead-in.
            let written = (ref.trim ?? 0) == 0 ? stem.writtenStarts ?? [] : []
            let entry = written.min() ?? begin
            if entry < boundary - 0.25 {
                let from = max(0, Int(boundary * Stereo.rate) - stem.start)
                if !earlierScore, from < stem.audio.count {
                    earlierScore = (from..<stem.audio.count).contains {
                        abs(stem.audio.l[$0]) > 0.0001 || abs(stem.audio.r[$0]) > 0.0001
                    }
                }
                continue
            }
            // A part that cuts off well before the end may be driving the
            // climax rather than opening another phrase over the tail.
            guard end >= scene.duration - 0.75,
                !stem.isReference, let id = ref.id, !id.isEmpty, id.count <= 64,
                entry >= boundary, written.contains(where: { $0 >= entry + 0.3 }),
                stem.audio.peak > 0.0001
            else { continue }
            candidates.append(id)
        }
        guard earlierScore, !candidates.isEmpty, candidates.count <= 4,
            let data = try? JSONEncoder().encode(candidates), let ids = String(data: data, encoding: .utf8)
        else { return nil }
        let comparison =
            canListen
            ? "If permitted, use audio_listen with picture:true, compare:true, start:\(Format.number(start)), duration:7, omit:\(ids)."
            : "Compare mix_check from:\(Format.number(start)), picture:true with and without omit:\(ids). Measurements alone cannot judge the ending."
        return
            "Late musical entries over an earlier score. Does the return change the meaning or restart a finished phrase? \(comparison) Preserve intentional reprises."
    }

    /// Flag a sparse accent on a sustained action for a listen. Entirely
    /// silent actions are a valid editorial decision. Ignore beds and speech.
    static func gestureNotes(_ scene: Scene, stems: [SceneMix.Stem]) -> [String] {
        let effects = stems.filter { !$0.isReference && !["voice", "music", "ambience"].contains($0.ref.role ?? "") }
        guard !effects.isEmpty else { return [] }
        let bin = Int(Stereo.rate / 20)
        var active = Set<Int>()
        for stem in effects {
            let threshold = max(0.0005, stem.audio.peak * 0.04)
            for base in stride(from: 0, to: stem.audio.count, by: bin) {
                if (base..<min(base + bin, stem.audio.count)).contains(where: {
                    abs(stem.audio.l[$0]) > threshold || abs(stem.audio.r[$0]) > threshold
                }) {
                    active.insert((stem.start + base) / bin)
                }
            }
        }
        var notes = [String]()
        let friction = effects.filter { $0.ref.src.hasPrefix("gesture-trace") }
        if friction.count >= 2, scene.nodes.contains(where: { $0.props.values.contains(where: \.isAnimated) }),
            !scene.nodes.contains(where: { $0.props["trim"]?.isAnimated == true })
        {
            let ids = friction.prefix(6).map(\.id).joined(separator: ", ")
            notes.append(
                "Repeated friction (\(ids)) without a trim animation. Is a surface being drawn? For a signal changing hands, audition the handoff alone and let the score carry its travel."
            )
        }
        for node in scene.nodes {
            var start = node.start ?? 0
            let span: Double, action: String
            if node.type == "text", let r = node.props["reveal"]?.json.object,
                (r["by"]?.string ?? "char") == "char", let text = node.props["text"]?.json.string
            {
                start += r["delay"]?.double ?? 0
                span = Double(text.filter { !$0.isWhitespace }.count - 1) * (r["stagger"]?.double ?? 0.03)
                action = "character reveal"
            } else if case .keys(let k) = node.props["trim"], k.count == 2, k[0].v != k[1].v {
                start += k[0].t
                span = k[1].t - k[0].t
                action = "stroke"
            } else {
                continue
            }
            let end = min(scene.duration, node.end ?? scene.duration, start + span)
            guard start >= 0, end - start >= 0.5, end <= 180 else { continue }
            let range = Int(start * 20)..<Int(end * 20)
            let count = range.filter { active.contains($0) }.count
            guard count > 0, count * 3 < range.count else { continue }
            notes.append(
                "\(node.id) \(action) at \(Format.number(start))–\(Format.number(end))s. Brief effects during longer motion. Is the accent intentional? If representing the action, match the rhythm or travel with sound_fit, or leave it to the score."
            )
            if notes.count == 3 { break }
        }
        return notes
    }

    private static let bundled = Set(Foley.recordings.map(\.id) + MotionRecording.allCases.map(\.id))

    private static func recording(_ clip: AudioRef) -> String {
        let stem = (clip.src as NSString).deletingPathExtension
        guard !bundled.contains(stem), let dash = stem.lastIndex(of: "-"),
            let suffix = Int(stem[stem.index(after: dash)...]), suffix > 1,
            bundled.contains(String(stem[..<dash]))
        else { return stem }
        return String(stem[..<dash])
    }

    /// Offer a matched A/B on the busiest passage. Different source names
    /// suggest what to audition, never a veto or a limit on layered design.
    static func materialComparison(_ scene: Scene) -> String? {
        let tracks = scene.arrangedSounds.filter { $0.mute != true && ($0.gain ?? 1) > 0 }
        guard scene.duration >= 0.5, tracks.contains(where: { $0.role == "music" }) else { return nil }
        let cues = tracks.filter {
            ($0.role ?? "sfx") == "sfx" && $0.id != nil && bundled.contains(recording($0))
                && (0..<scene.duration).contains($0.offset ?? 0)
        }.sorted { ($0.offset ?? 0) < ($1.offset ?? 0) }
        let duration = min(6, scene.duration)
        var best = 3, start = 0.0, omit = [String]()
        var counts = [String: Int]()
        var low = 0
        for (i, cue) in cues.enumerated() {
            let now = cue.offset ?? 0
            counts[recording(cue), default: 0] += 1
            while low < i && (cues[low].offset ?? 0) < now - duration + 0.5 {
                let key = recording(cues[low])
                counts[key, default: 0] -= 1
                if counts[key] == 0 { counts[key] = nil }
                low += 1
            }
            if counts.count > best {
                best = counts.count
                start = max(0, min(scene.duration - duration, (cues[low].offset ?? 0) - 0.25))
                omit = cues[low...i].compactMap(\.id)
            }
        }
        guard !omit.isEmpty else { return nil }
        let args: JSONValue = [
            "scene": .string(scene.id), "start": .number(start), "duration": .number(duration),
            "compare": true, "picture": true, "omit": .array(omit.map(JSONValue.string)),
        ]
        return
            "\(best) distinct effect recordings enter within \(duration)s over music. Test audio_listen \(compactJSON(args)) if permitted. Which causes would a viewer hear? Keep the layers that make those actions legible. Lose any incidental objects the sounds introduce."
    }

    static func repetitionNotes(_ clips: [AudioRef]) -> [String] {
        let effects = clips.filter { !["voice", "music", "ambience"].contains($0.role ?? "") && $0.mute != true }
        let groups = Dictionary(grouping: effects) { clip in
            bundled.contains(recording(clip)) ? recording(clip) : clip.src
        }
        guard let most = groups.values.max(by: { $0.count < $1.count }), let source = most.first?.src,
            most.count >= 5, most.count * 3 >= effects.count
        else { return [] }
        let ids = most.compactMap(\.id).prefix(12).joined(separator: ", ")
        return [
            "One recording (\(source)) accounts for \(most.count) of \(effects.count) effects across \(ids). Compare a passage without this family using audio_listen compare with picture. Reuse fits the same repeated action. If these are different actions, remove the borrowed hits and reconstruct only what the music leaves missing. Pitch and gain alone preserve the original association."
        ]
    }
}
