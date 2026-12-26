import Foundation

/// A single clock for PNGs, encoded frames, progress and the joined soundtrack.
/// Resolution can change at a cut, but the aspect ratio and output width cannot.
struct ExportPlan {
    let scenes: [Scene]
    let project: Project
    let options: ExportOptions
    let timeline: ProjectTimeline
    let movieSize: (width: Int, height: Int)
    private let renderWidth: Double

    init(scenes: [Scene], project: Project, options: ExportOptions, checkInputs: (Scene) throws -> Void) throws {
        guard let first = scenes.first else { throw RenderError.setup("no scenes to export") }
        for scene in scenes {
            try Self.checkNumbers(scene: scene, project: project, options: options)
            try checkInputs(scene)
        }
        let (cw, ch) = project.size(for: first)
        for scene in scenes.dropFirst() {
            let (w, h) = project.size(for: scene)
            if abs(Double(w) / Double(h) - Double(cw) / Double(ch)) > 0.01 {
                throw RenderError.setup(
                    "can't join “\(scene.name ?? scene.id)” (\(w)×\(h)) after “\(first.name ?? first.id)” (\(cw)×\(ch)): "
                        + "the scenes have different shapes")
            }
        }
        self.scenes = scenes
        self.project = project
        self.options = options
        timeline = ProjectTimeline(scenes: scenes, fps: options.fps ?? first.fps ?? project.fps)
        func even(_ n: Int) -> Int { max(2, Int((Double(n) * options.scale / 2).rounded()) * 2) }
        movieSize = (even(cw), even(ch))
        // PNG rendering rounds each dimension at the source scale. Video
        // codecs need even dimensions before the per-shot scale is computed.
        renderWidth = options.format == .png ? Double(cw) * options.scale : Double(movieSize.width)
    }

    var transparent: Bool {
        switch options.format {
        case .prores: return options.transparent ?? true
        case .png: return options.transparent ?? false
        case .mp4, .hevc: return false
        }
    }

    struct Frame {
        let scene: Scene
        let local: Int
        let time: Double
        let scale: Double
    }

    func frame(_ index: Int) -> Frame {
        let location = timeline.locate(frame: index) ?? (index: 0, local: 0)
        let scene = scenes[location.index]
        return Frame(
            scene: scene, local: location.local, time: Double(location.local) / timeline.fps,
            scale: renderWidth / Double(project.size(for: scene).0))
    }

    private static func checkNumbers(scene: Scene, project: Project, options o: ExportOptions) throws {
        let (w, h) = project.size(for: scene)
        _ = try SafeNumber.int(Double(w), "canvas width", in: 1...SafeNumber.maxCanvas)
        _ = try SafeNumber.int(Double(h), "canvas height", in: 1...SafeNumber.maxCanvas)
        _ = try SafeNumber.positive(o.fps ?? scene.fps ?? project.fps, "fps", max: SafeNumber.maxFPS)
        _ = try SafeNumber.positive(o.scale, "scale", max: SafeNumber.maxScale)
        // Finite zero and negative durations have always produced a single still.
        if !scene.duration.isFinite || scene.duration > 0 {
            _ = try SafeNumber.positive(scene.duration, "scene duration (seconds)", max: SafeNumber.maxDuration)
        }
    }
}
