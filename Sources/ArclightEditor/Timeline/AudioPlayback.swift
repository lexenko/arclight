import AVFoundation
import ArclightCore
import QuartzCore

/// Prepare one sample-accurate monitor mix per edit. Transport changes only
/// seek the prepared file. Never build an audio graph on a display tick.
final class AudioPlayback {
    static func attach(_ doc: EditorDocument) {
        if doc.audioPlayback == nil { doc.audioPlayback = AudioPlayback(doc) }
    }

    static func audition(_ doc: EditorDocument) {
        guard doc.scrubAudio, !doc.playing, doc.monitorVolume > 0, let output = doc.audioPlayback else { return }
        output.scrub()
    }

    struct Input: Equatable {
        let scene: Scene
        let stamps: [Double]

        init(_ source: Scene, solo: String?, assets: URL) {
            var s = Scene(id: source.id, duration: source.duration)
            s.loudness = source.loudness
            if let solo, let ref = solo == EditorDocument.sceneAudioId ? source.audio : source.sound(solo) {
                var audible = ref
                audible.mute = nil
                if solo == EditorDocument.sceneAudioId { s.audio = audible } else { s.sounds = [audible] }
            } else {
                s.audio = source.audio
                s.sounds = source.arrangedSounds
            }
            scene = s
            stamps = Set(s.audibleClips.map(\.src)).sorted().map {
                FileStamp.of(AssetPath.url($0, assets: assets).path)
            }
        }
        func render(assets: URL) throws -> (file: ProjectMix, missing: Bool) {
            let result = SceneMix.render(scene, assets: assets, retainStems: false)
            return (
                try ProjectMix(SceneMix.master(result.mix, loudness: scene.loudness), includePeaks: false),
                !result.missing.isEmpty
            )
        }
    }

    private weak var doc: EditorDocument?
    private var watches: [AnyObject] = []
    private var input: Input?
    private var mix: ProjectMix?
    private var player: AVAudioPlayer?
    private var stream: StreamingMonitor?
    private enum Prepared {
        case mixed(ProjectMix, AVAudioPlayer, Bool)
        case streaming(StreamingMonitor)
    }
    private var timer: Timer?
    private var lastScrub = 0.0
    private var pendingScrub = false
    private static let queue = DispatchQueue(label: "arclight.monitor", qos: .userInitiated)
    private var work: DispatchWorkItem?
    private var generation = 0

    private init(_ doc: EditorDocument) {
        self.doc = doc
        watches = [
            Watch({ [weak doc] in doc?.playing }) { [weak self] in self?.sync() },
            Watch({ [weak doc] in doc?.rate }) { [weak self] in self?.sync() },
            Watch({ [weak doc] in doc.map { Input($0.scene, solo: $0.soloSound, assets: $0.assets) } }) {
                [weak self] in self?.sync()
            },
        ]
        sync()
    }

    deinit { work?.cancel(); timer?.invalidate() }

    private func sync() {
        guard let doc else { return }
        stop()
        pendingScrub = false
        let next = Input(doc.scene, solo: doc.soloSound, assets: doc.assets)
        if next != input {
            generation += 1
            work?.cancel()
            work = nil
            stream = nil
            player = nil
            mix = nil
            input = next
            doc.preparingAudio = false
        }
        guard !next.scene.audibleClips.isEmpty else { return }
        if player != nil || stream != nil {
            play()
        } else if work == nil && (doc.playing || next.scene.duration <= 180) {
            prepare(next)
        }
    }

    private func prepare(_ next: Input) {
        guard let doc else { return }
        doc.preparingAudio = true
        let assets = doc.assets, token = generation
        let job = DispatchWorkItem { [weak self] in
            let result = Result<Prepared, Error> {
                if next.scene.duration > 180 {
                    return .streaming(StreamingMonitor(scene: next.scene, assets: assets))
                }
                let (file, missing) = try next.render(assets: assets)
                let player = try AVAudioPlayer(contentsOf: file.url)
                player.prepareToPlay()
                return .mixed(file, player, missing)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.generation, let doc = self.doc else { return }
                self.work = nil
                doc.preparingAudio = false
                if doc.playing && doc.rate == 1 { doc.lastTick = CACurrentMediaTime() }
                do {
                    let missing: Bool
                    switch try result.get() {
                    case .mixed(let file, let player, let failed):
                        self.mix = file
                        self.player = player
                        missing = failed
                    case .streaming(let stream):
                        self.stream = stream
                        missing = stream.missing
                    }
                    if missing { doc.flash("Some audio files could not be read") }
                    if self.pendingScrub && !doc.playing { self.scrub() } else { self.play() }
                } catch {
                    doc.flash("Could not prepare audio · \(error.localizedDescription)")
                }
            }
        }
        work = job
        Self.queue.asyncAfter(deadline: .now() + (doc.playing ? 0 : 0.08), execute: job)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        player?.pause()
        stream?.pause()
    }

    private func scrub() {
        guard let doc, let input, !input.scene.audibleClips.isEmpty else { return }
        guard player != nil || stream != nil else {
            pendingScrub = true
            if work == nil { prepare(input) }
            return
        }
        let now = CACurrentMediaTime()
        guard now - lastScrub > 0.055 else { return }
        lastScrub = now
        stop()
        player?.volume = doc.monitorVolume * 0.65
        player?.currentTime = doc.time
        player?.play()
        stream?.update(time: doc.time, volume: doc.monitorVolume * 0.65)
        let end = Timer(timeInterval: 0.085, repeats: false) { [weak self] _ in self?.stop() }
        timer = end
        RunLoop.main.add(end, forMode: .common)
    }

    private func play() {
        guard let doc, doc.playing, doc.rate == 1 else { return }
        if let player {
            player.volume = doc.monitorVolume
            player.currentTime = doc.playTime
            guard player.play() else { doc.flash("Could not start audio playback"); return }
        }
        stream?.update(time: doc.playTime, volume: doc.monitorVolume)
        doc.lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.update() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func update() {
        guard let doc, doc.playing, doc.rate == 1 else { stop(); return }
        let time = doc.tick()
        guard doc.playing else { stop(); return }
        guard let player else { stream?.update(time: time, volume: doc.monitorVolume); return }
        if player.volume != doc.monitorVolume { player.volume = doc.monitorVolume }
        if abs(time - player.currentTime) > 0.06 {
            player.currentTime = time
            if !player.isPlaying { player.play() }
        }
    }
}
