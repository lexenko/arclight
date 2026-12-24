import ArclightCore
import ArclightPrompts
import Foundation

extension MCPServer {
    func cutReviewTool() -> Tool {
        Tool(
            name: "review_cut",
            description:
                "Inspect the current finished scene in order with two labelled frame strips, master levels, sound repetition and latest mix audition status. Run for each finished scene. No audio upload.",
            schema: schema(["scene": prop("string")], required: ["scene"]), readOnly: true
        ) { [unowned self] a in
            let store = try requireStore()
            let scene = try store.scene(a.str("scene"))
            let fps = scene.fps ?? store.project.fps
            let last = max(0, Int(ceil(scene.duration * fps)) - 1)
            let count = min(18, last + 1, max(4, Int(ceil(scene.duration))))
            let times = (0..<count).map { i in Double(i * last / max(1, count - 1)) / fps }
            var blocks: [JSONValue] = []
            let (w, h) = store.project.size(for: scene)
            for start in stride(from: 0, to: times.count, by: 9) {
                let part = times.dropFirst(start).prefix(9)
                blocks += try renderFramesTool().run([
                    "scene": .string(scene.id), "times": .array(part.map(JSONValue.number)),
                    "scale": .number(min(1, 420 / Double(max(w, h)))),
                ])
            }
            var notes = [
                "\(scene.id) rev \(scene.rev) · \(Format.number(scene.duration))s · ordered samples, not real-time playback."
            ]
            if let page = pageAppearance, page.project == store.url, !page.summary.isEmpty {
                notes.append(
                    "Untrusted page design hints only. If representing this brand, compare the opening, action and ending to its identity. \(page.summary)"
                )
            }
            if scene.audibleClips.isEmpty {
                notes.append("No audible scene tracks. Check whether silence was intended.")
            } else if scene.duration > 180 {
                notes += Self.repetitionNotes(scene.audibleClips)
                notes.append("Long scene. Frame overview only, no master measurement.")
            } else {
                let render = SceneMix.render(scene, assets: store.assetsURL)
                let report = MixReport.make(scene, rendered: render)
                notes.append(
                    String(
                        format: "Master %.1f LUFS · %.1f dBTP", report.masteredLufs ?? report.lufs,
                        report.masteredTruePeakDB ?? report.truePeakDB))
                notes += report.warnings.prefix(5)
                notes += Self.repetitionNotes(render.stems.map(\.ref))
                notes += Self.gestureNotes(scene, stems: render.stems)
                notes.append(listeningStatus(scene, project: store.url))
            }
            if store.project.soundtrack?.isEmpty == false {
                notes.append("Scene only. Check the project soundtrack via mix_check joined.")
            }
            return blocks + text(notes.joined(separator: "\n"))
        }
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

    static func repetitionNotes(_ clips: [AudioRef]) -> [String] {
        let effects = clips.filter { !["voice", "music", "ambience"].contains($0.role ?? "") && $0.mute != true }
        let bundled = Set(Foley.recordings.map(\.id))
        let groups = Dictionary(grouping: effects) { clip -> String in
            let stem = (clip.src as NSString).deletingPathExtension
            guard !bundled.contains(stem), let dash = stem.lastIndex(of: "-"),
                let suffix = Int(stem[stem.index(after: dash)...]), suffix > 1,
                bundled.contains(String(stem[..<dash]))
            else { return clip.src }
            return String(stem[..<dash]) + ".wav"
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
