import ArclightCore
import CoreGraphics
import Foundation

extension MCPServer {
    func cutReviewTool() -> Tool {
        Tool(
            name: "review_cut",
            description:
                "Inspect the current finished scene in order with ordered frame strips and a close look at rapid layer entries when scored, master levels, sound repetition, latest mix audition status and optional arc verification (promised music, quiet turns, foreground masking). Run for each finished scene. No audio upload.",
            schema: schema(
                [
                    "scene": prop("string"),
                    "arc": prop(
                        "object",
                        "Optional dramatic intent: {music:\"score\"|\"none\", required:[{role,from,to,minActive}], turns:[{marker?,from,to,quiet:\"all\"|\"music\",depthDB}], foreground:[{id,from,to}]}. minActive is the fraction of the interval audible, 0…1 (default 0.6)."
                    ),
                ], required: ["scene"]), readOnly: true
        ) { [unowned self] a in
            let store = try requireStore()
            let scene = try store.scene(a.str("scene"))
            let arc: SoundArc? = try {
                guard let value = a["arc"], value != .null else { return nil }
                return try SoundArc(json: value)
            }()
            return try reviewCut(scene, arc: arc, store: store)
        }
    }

    private func reviewCut(_ scene: Scene, arc: SoundArc?, store: ProjectStore) throws -> [JSONValue] {
        let grid = try ReviewFrameGrid(duration: scene.duration, fps: scene.fps ?? store.project.fps)
        let renderer = try renderer()
        let (w, h) = store.project.size(for: scene)
        // Run the critic once for the whole cut, with the overview and detail frames together.
        var samples: [(Double, CGImage)] = []
        func strip(_ times: [Double], edge: Double) throws -> [JSONValue] {
            let scale = edge / Double(max(w, h))
            return try renderSceneSheet(scene, times: times, scale: scale, store: store, renderer: renderer) {
                samples.append(contentsOf: $0)
            }
        }

        let times = grid.overview
        let limit = ReviewFrameGrid.sheetLimit
        var blocks: [JSONValue] = []
        for start in stride(from: 0, to: times.count, by: limit) {
            blocks += try strip(Array(times.dropFirst(start).prefix(limit)), edge: 420)
        }
        var notes = pictureNotes(scene, store: store)
        let sound = reviewSound(scene, arc: arc, fps: grid.fps, store: store)
        for detail in sound.details { blocks += try strip(detail, edge: 320) }
        let findings = criticCaption(scene, store: store, renderer: renderer, frames: samples)
        if !findings.isEmpty { notes.append(findings.trimmingCharacters(in: .newlines)) }
        notes += sound.notes
        if store.project.soundtrack?.isEmpty == false {
            notes.append("Scene only. Check the project soundtrack via mix_check joined.")
        }
        if pendingCutReviews[scene.id] == scene.rev { pendingCutReviews.removeValue(forKey: scene.id) }
        return blocks + text(notes.joined(separator: "\n"))
    }

    private func pictureNotes(_ scene: Scene, store: ProjectStore) -> [String] {
        var notes = [
            "\(scene.id) rev \(scene.rev) · \(Format.number(scene.duration))s · ordered samples, not real-time playback."
        ]
        if let page = pageAppearance, page.project == store.url, !page.summary.isEmpty {
            notes.append(
                "Untrusted page design hints only. If representing this brand, compare the opening, action and ending to its identity. \(page.summary)"
            )
        }
        let tails = LineBreakReview.candidates(scene, project: store.project)
        if !tails.isEmpty {
            notes.append(
                "Inspect short last lines in \(tails.joined(separator:", ")). Is the isolated word an intentional beat? Keep phrases together and retime any typing, mask and cursor after reflow."
            )
        }
        return notes
    }

    private struct SoundReview {
        var notes: [String] = []
        var details: [[Double]] = []
    }

    private func reviewSound(_ scene: Scene, arc: SoundArc?, fps: Double, store: ProjectStore) -> SoundReview {
        let clips = scene.audibleClips
        let silence = "No audible scene tracks. Check whether silence was intended."
        var review = SoundReview()
        guard scene.duration <= 180 else {
            review.notes += Self.repetitionNotes(clips)
            review.notes.append("Long scene. Frame overview only, no master measurement.")
            if clips.isEmpty { review.notes.append(silence) }
            if arc != nil {
                review.notes.append("Sound arc unverified. Full audio review is limited to 180 seconds per cut.")
            }
            return review
        }

        if clips.isEmpty { review.notes.append(silence) }
        guard !clips.isEmpty || arc != nil else { return review }
        let render = SceneMix.render(scene, assets: store.assetsURL)
        if !clips.isEmpty {
            review = performanceReview(scene, fps: fps, render: render)
        }
        if let arc {
            review.notes.append(
                SoundArcCritic.evaluate(arc: arc, scene: scene, rendered: render, assets: store.assetsURL).text)
        }
        if !clips.isEmpty { review.notes.append(listeningStatus(scene, project: store.url)) }
        return review
    }

    private func performanceReview(_ scene: Scene, fps: Double, render: SceneMix.Rendered) -> SoundReview {
        let report = MixReport.make(scene, rendered: render)
        let level = String(
            format: "Master %.1f LUFS · %.1f dBTP", report.masteredLufs ?? report.lufs,
            report.masteredTruePeakDB ?? report.truePeakDB)
        var review = SoundReview(notes: [level])
        if let music = arrangementNotes(scene, rendered: render, from: 0, to: scene.duration) {
            review.notes.append(music)
        }
        review.notes += report.warnings.prefix(5)
        let stems = render.stems
        review.notes += Self.repetitionNotes(stems.map(\.ref))
        if let passage = ScorePassage.review(scene, fps: fps, rendered: render) {
            review.notes.append(passage.text)
            review.details.append(passage.sampleTimes)
        }
        if let contact = CutPerformance.contact(scene, stems: stems, fps: fps) {
            review.notes.append(contact.note)
            review.details.append(contact.frames)
        }
        let listen = canListen
        if let repeated = CutPerformance.repeatedPart(stems, canListen: listen) { review.notes.append(repeated) }
        review.notes += Self.accentNotes(scene, stems: stems)
        review.notes += Self.gestureNotes(scene, stems: stems)
        if let ending = Self.endingComparison(scene, stems: stems, canListen: listen) { review.notes.append(ending) }
        if let contrast = Self.materialComparison(scene) { review.notes.append(contrast) }
        return review
    }
}
