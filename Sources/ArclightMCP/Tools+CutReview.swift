import ArclightCore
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
                notes.append(listeningStatus(scene, project: store.url))
            }
            if store.project.soundtrack?.isEmpty == false {
                notes.append("Scene only. Check the project soundtrack via mix_check joined.")
            }
            return blocks + text(notes.joined(separator: "\n"))
        }
    }

    static func repetitionNotes(_ clips: [AudioRef]) -> [String] {
        let effects = clips.filter { !["voice", "music", "ambience"].contains($0.role ?? "") && $0.mute != true }
        let groups = Dictionary(grouping: effects, by: \.src)
        guard let most = groups.values.max(by: { $0.count < $1.count }), let source = most.first?.src,
            most.count >= 5, most.count * 3 >= effects.count
        else { return [] }
        return [
            "One source (\(source)) accounts for \(most.count) of \(effects.count) effects. Check if the repetition follows a visible action. Compare a quieter passage before keeping it."
        ]
    }
}
