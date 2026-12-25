import AVFoundation
import ArclightCore
import Observation
import QuartzCore

/// The joined view has its own playhead. Crossing a cut never opens a document,
/// drops an undo stack or starts an audio engine for the next scene.
@Observable final class ProjectPlayback {
    let scenes: [Scene]
    let project: Project
    let timeline: ProjectTimeline
    let assets: URL
    var time: Double
    var playing = false
    var loop = false
    var range: ClosedRange<Double>?
    var volume: Float = 1 { didSet { player?.volume = volume } }
    var duration: Double { max(timeline.duration, player?.duration ?? 0) }
    var peaks: [Float] = []
    var preparing = false
    var error: String?
    var waiting = false
    var speed: Float = 1
    private var player: AVAudioPlayer?
    @ObservationIgnored private var anchor = 0.0
    @ObservationIgnored private var instant = 0.0
    @ObservationIgnored private var work: Task<ProjectMix?, Error>?
    @ObservationIgnored private var mix: ProjectMix?
    @ObservationIgnored weak var cache: PlaybackCache?

    init?(scenes: [Scene], project: Project, assets: URL, current: String, time: Double) {
        guard let first = scenes.first else { return nil }
        self.scenes = scenes
        self.project = project
        self.assets = assets
        let map = ProjectTimeline(scenes: scenes, fps: first.fps ?? project.fps)
        timeline = map
        let i = scenes.firstIndex(where: { $0.id == current }) ?? 0
        self.time = min(
            Double(map.starts[i] + map.counts[i] - 1) / map.fps,
            Double(map.starts[i]) / map.fps + max(0, time))
    }

    var shot: (index: Int, local: Int) { timeline.locate(seconds: time) ?? (0, 0) }
    var active: Scene { scenes[shot.index] }

    @MainActor func prepare() async {
        guard !preparing, mix == nil,
            !ProjectSound.plan(project).soundtrack.isEmpty || scenes.contains(where: { !$0.audibleClips.isEmpty })
        else { return }
        preparing = true
        let key = ProjectMix.Key(scenes: scenes, project: project, assets: assets)
        let previous = cache?.value
        let task = Task<ProjectMix?, Error>.detached(priority: .userInitiated) { [scenes, project, assets, timeline] in
            if let previous, previous.key == key { return previous.mix }
            return try ProjectMix.make(scenes, project, assets, timeline)
        }
        work = task
        defer { preparing = false; work = nil }
        do {
            let prepared = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            try Task.checkCancellation()
            if let prepared {
                let audio = try AVAudioPlayer(contentsOf: prepared.url)
                audio.enableRate = true
                audio.volume = volume
                audio.prepareToPlay()
                player = audio
                mix = prepared
                cache?.value = (key, prepared)
                peaks = prepared.peaks
            }
        } catch is CancellationError { waiting = false; return } catch {
            self.error = String(describing: error); waiting = false
        }
        if waiting { waiting = false; start() }
    }

    func toggle() {
        if playing || waiting { pause() } else if preparing { waiting = true } else { start() }
    }

    private func start() {
        let bounds = range ?? 0...duration
        if time >= bounds.upperBound || time < bounds.lowerBound { time = bounds.lowerBound }
        anchor = time
        if let player {
            player.currentTime = time
            player.rate = speed
            if !player.play() { error = "Could not start audio playback." }
        }
        instant = CACurrentMediaTime()
        playing = true
    }

    func pause() {
        player?.pause()
        playing = false
        waiting = false
    }

    func close() { pause(); work?.cancel() }

    func advance() {
        guard playing else { return }
        let t =
            player.flatMap { $0.isPlaying ? $0.currentTime : nil }
            ?? (anchor + (CACurrentMediaTime() - instant) * Double(speed))
        let bounds = range ?? 0...duration
        if t >= bounds.upperBound {
            pause()
            time = loop ? bounds.lowerBound : bounds.upperBound
            if loop { start() }
        } else {
            time = t
        }
    }

    func seek(_ t: Double) {
        pause()
        time = max(0, min(duration, (t * timeline.fps).rounded() / timeline.fps))
    }

    func cut(_ forward: Bool) {
        let i = shot.index
        let next = forward ? i + 1 : (time > Double(timeline.starts[i]) / timeline.fps + 0.0001 ? i : max(0, i - 1))
        seek(next < scenes.count ? Double(timeline.starts[next]) / timeline.fps : timeline.duration)
    }

    func mark(_ start: Bool) {
        let lower = start ? time : range?.lowerBound ?? 0
        let upper = start ? range?.upperBound ?? duration : time
        guard lower < upper else { return }
        range = lower...upper
        loop = true
    }
}

final class PlaybackCache {
    fileprivate var value: (key: ProjectMix.Key, mix: ProjectMix)?
}

final class ProjectMix: Sendable {
    struct Key: Equatable, Sendable {
        var scenes: [Scene]
        var project: Project
        var stamps: [Double]
        init(scenes: [Scene], project: Project, assets: URL) {
            self.scenes = scenes
            self.project = project
            let clips = scenes.flatMap(\.audibleClips) + (project.soundtrack ?? [])
            stamps = Set(clips.map(\.src)).sorted().map { FileStamp.of(AssetPath.url($0, assets: assets).path) }
        }
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
    let peaks: [Float]
    init(_ stereo: Stereo, includePeaks: Bool = true) throws {
        var bins = [Float](repeating: 0, count: includePeaks ? min(8192, stereo.count) : 0)
        for i in 0..<(includePeaks ? stereo.count : 0) {
            let j = i * bins.count / stereo.count
            bins[j] = max(bins[j], abs(stereo.l[i]), abs(stereo.r[i]))
        }
        peaks = bins
        do { try SceneMix.write(stereo, to: url) } catch { try? FileManager.default.removeItem(at: url); throw error }
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    static func make(_ scenes: [Scene], _ project: Project, _ assets: URL, _ map: ProjectTimeline) throws -> ProjectMix?
    {
        try Task.checkCancellation()
        guard
            let stereo = try ProjectSound.exportMix(
                scenes: scenes, counts: map.counts, fps: map.fps, project: project, assets: assets)
        else { return nil }
        try Task.checkCancellation()
        return try ProjectMix(stereo)
    }
}

extension EditorDocument {
    func showProject() {
        guard !isThumbnail, !scene.isDraft, !scenes.isEmpty else { return }
        playing = false
        endSoundComparison()
        guard saveNow().succeeded else { return }
        overview = ProjectPlayback(scenes: scenes, project: project, assets: assets, current: scene.id, time: time)
        overview?.cache = playbackCache
        overview?.volume = monitorVolume
    }

    func closeProject(edit: Bool) {
        guard let p = overview else { return }
        p.close()
        monitorVolume = p.volume
        overview = nil
        guard edit else { return }
        let shot = p.shot
        let id = p.scenes[shot.index].id
        if scene.id != id { open(scene: id) }
        guard scene.id == id else { return }
        time = min(scene.duration, Double(shot.local) / p.timeline.fps)
        followPlayhead()
    }
}
