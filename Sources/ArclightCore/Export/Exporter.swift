import AVFoundation
import Foundation

public enum ExportFormat: String, CaseIterable, Sendable {
    case mp4
    case hevc
    case prores
    case png

    var fileType: AVFileType { self == .prores ? .mov : .mp4 }
    public var ext: String {
        switch self {
        case .mp4: return "mp4";
        case .hevc: return "hevc.mp4";
        case .prores: return "mov";
        case .png: return "png"
        }
    }
    var codec: AVVideoCodecType {
        switch self {
        case .mp4, .png: return .h264;
        case .hevc: return .hevc;
        case .prores: return .proRes4444
        }
    }
}

public struct ExportOptions: Sendable {
    public var format: ExportFormat = .mp4
    public var scale: Double = 1
    public var fps: Double?
    public var bitrateMbps: Double?
    public var transparent: Bool?
    public init() {}
}

public struct ExportResult: Sendable {
    public var url: URL
    public var frames: Int
    public var width: Int, height: Int
    public var fps: Double
    public var seconds: Double
}

public final class Exporter {
    let renderer: Renderer
    private let collisionPolicy: ExportCollisionPolicy
    public init(renderer: Renderer, collisionPolicy: ExportCollisionPolicy = .fail) {
        self.renderer = renderer
        self.collisionPolicy = collisionPolicy
    }

    public var isCancelled: () -> Bool = { false }

    public func export(
        scene: Scene, project: Project, assets: URL?, to url: URL, options o: ExportOptions,
        progress: ((Int, Int) -> Void)? = nil
    ) throws -> ExportResult {
        var single = project
        single.soundtrack = nil
        single.soundTail = nil
        return try export(scenes: [scene], project: single, assets: assets, to: url, options: o, progress: progress)
    }

    public func export(
        scenes: [Scene], project: Project, assets: URL?, to url: URL, options o: ExportOptions,
        progress: ((Int, Int) -> Void)? = nil
    ) throws -> ExportResult {
        guard let first = scenes.first else { throw RenderError.setup("no scenes to export") }
        if isCancelled() { throw CancellationError() }
        let isSequence = o.format == .png
        let base = url.deletingPathExtension().lastPathComponent
        let target =
            isSequence ? url.deletingLastPathComponent().appendingPathComponent(base + "_png", isDirectory: true) : url
        let destination = try ExportDestination(target, policy: collisionPolicy, directory: isSequence)
        defer { destination.cleanup() }
        var result = try renderer.withExportSettings {
            let plan = try ExportPlan(scenes: scenes, project: project, options: o) { scene in
                try MediaInventory.checkVisualInputs(
                    scene, project: project, assets: assets, expr: renderer.evaluator.expr)
            }
            let start = Date()
            let size: (Int, Int)
            if isSequence {
                size = try exportPNGSequence(
                    plan, name: scenes.count == 1 ? first.id : base, assets: assets, to: destination.staged,
                    progress: progress)
            } else {
                try exportMovie(plan, assets: assets, to: destination.staged, progress: progress)
                size = plan.movieSize
            }
            return ExportResult(
                url: destination.staged, frames: plan.timeline.frames, width: size.0, height: size.1,
                fps: plan.timeline.fps, seconds: Date().timeIntervalSince(start))
        }
        if isCancelled() { throw CancellationError() }
        result.url = try destination.publish()
        return result
    }

    private func exportMovie(
        _ plan: ExportPlan, assets: URL?, to url: URL, progress: ((Int, Int) -> Void)?
    ) throws {
        try MovieEncoder(plan: plan, renderer: renderer, url: url).write(
            assets: assets, isCancelled: isCancelled, progress: progress)
        if isCancelled() { throw CancellationError() }
        let timeline = plan.timeline
        guard
            let mix = try ProjectSound.exportMix(
                scenes: plan.scenes, counts: timeline.counts, fps: timeline.fps, project: plan.project, assets: assets)
        else { return }
        let seconds = ProjectSound.plan(plan.project).enabled ? mix.duration : timeline.duration
        try muxAudio(mix, to: url, options: plan.options, assets: assets, seconds: seconds)
    }

    public static func joinedName(_ projectName: String) -> String {
        let base = AudioFiles.slug(projectName)
        return base == "sound" && !projectName.lowercased().contains("sound") ? "all-scenes" : base
    }

    private func muxAudio(
        _ mix: Stereo, to url: URL, options o: ExportOptions, assets: URL?, seconds: Double
    ) throws {
        let wav = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).mix.wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        try SceneMix.write(mix, to: wav)
        guard
            try SceneAudio.mux(
                video: url, clips: [AudioRef(src: wav.path)], assets: assets, sceneDuration: seconds,
                output: url, fileType: o.format.fileType)
        else { throw RenderError.setup("Could not add the audio track to the movie.") }
    }

    private func exportPNGSequence(
        _ plan: ExportPlan, name: String, assets: URL?, to dir: URL, progress: ((Int, Int) -> Void)?
    ) throws -> (Int, Int) {
        try SafeName.component(name, what: "sequence name")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        var size = (0, 0)
        for i in 0..<plan.timeline.frames {
            if isCancelled() { throw CancellationError() }
            let frame = plan.frame(i)
            let img = try renderer.image(
                scene: frame.scene, project: plan.project, assets: assets, time: frame.time,
                scale: frame.scale, transparent: plan.transparent)
            size = (img.width, img.height)
            try ImageFile.writePNG(img, to: dir.appendingPathComponent(String(format: "%@_%05d.png", name, i)))
            progress?(i + 1, plan.timeline.frames)
        }
        return size
    }

    public func exportStill(
        scene: Scene, project: Project, assets: URL?, time: Double, to url: URL, scale: Double = 1,
        transparent: Bool = false
    ) throws -> URL {
        try renderer.withExportSettings {
            if isCancelled() { throw CancellationError() }
            try MediaInventory.checkVisualInputs(scene, project: project, assets: assets, expr: renderer.evaluator.expr)
            let destination = try ExportDestination(url, policy: collisionPolicy)
            defer { destination.cleanup() }
            let img = try renderer.image(
                scene: scene, project: project, assets: assets, time: time, scale: scale, transparent: transparent)
            try ImageFile.writePNG(img, to: destination.staged)
            if isCancelled() { throw CancellationError() }
            return try destination.publish()
        }
    }
}

extension Renderer {
    /// Exports always include every layer at final quality, including during
    /// preview isolation. Restore the editor's settings even on cancellation.
    func withExportSettings<T>(_ work: () throws -> T) rethrows -> T {
        let saved = (draft, only)
        draft = false
        only = nil
        defer { (draft, only) = saved }
        return try work()
    }
}
