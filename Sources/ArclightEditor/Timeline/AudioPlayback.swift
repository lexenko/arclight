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
        let soloStem: SoundStemRole?
        let stamps: [Double]

        init(_ source: Scene, solo: String?, soloStem: SoundStemRole? = nil, assets: URL) {
            var s = Scene(id: source.id, duration: source.duration)
            s.loudness = source.loudness
            s.stemMix = source.stemMix
            s.room = source.room
            if let solo, let ref = solo == EditorDocument.sceneAudioId ? source.audio : source.sound(solo) {
                let isRef = solo == EditorDocument.sceneAudioId
                var audible = ref
                audible.mute = nil
                let role = SoundStemRole.resolve(ref.role, isReference: isRef)
                if var map = s.stemMix, var entry = map[role.rawValue], entry.isMuted {
                    entry.mute = nil
                    if entry.isNeutral { map.removeValue(forKey: role.rawValue) } else { map[role.rawValue] = entry }
                    s.stemMix = map.isEmpty ? nil : map
                }
                if isRef { s.audio = audible } else { s.sounds = [audible] }
                self.soloStem = nil
            } else {
                s.audio = source.audio
                s.sounds = source.arrangedSounds
                self.soloStem = soloStem
            }
            scene = s
            let activeClips = s.resolvedAudibleClips(soloRole: self.soloStem).map(\.ref)
            stamps = Set(activeClips.map(\.src)).sorted().map {
                FileStamp.of(AssetPath.url($0, assets: assets).path)
            }
        }

        var hasAudibleOutput: Bool {
            !scene.resolvedAudibleClips(soloRole: soloStem).isEmpty
        }

        func render(assets: URL) throws -> (file: ProjectMix, missing: Bool) {
            let result = SceneMix.render(scene, assets: assets, retainStems: false, soloRole: soloStem)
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
    private var meterTick = 0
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
            Watch({ [weak doc] in doc?.monitorVolume }) { [weak self] in self?.refreshMeterStatus() },
            Watch({ [weak doc] in doc?.soundStudio.comparison.active }) { [weak self] in self?.sync() },
            Watch({ [weak doc] in doc?.soundStudio.comparison.originalLevels }) { [weak self] in
                guard let doc = self?.doc, doc.soundStudio.comparison.active else { return }
                doc.soundStudio.comparisonController?.switchSide(doc.soundStudio.comparison.side)
            },
            Watch({ [weak doc] in
                doc.map {
                    Input(
                        $0.scene, solo: $0.soloSound,
                        soloStem: $0.soundStudio.comparison.active ? nil : $0.soundStudio.soloStem,
                        assets: $0.assets)
                }
            }) {
                [weak self] in
                if let doc = self?.doc, doc.soundStudio.comparison.active,
                    doc.soundStudio.comparison.candidateScene == nil
                {
                    doc.prepareSoundComparison()
                }
                self?.sync()
            },
        ]
        sync()
    }

    deinit { work?.cancel(); timer?.invalidate() }

    func comparisonReady() {
        sync()
    }

    private func sync() {
        guard let doc else { return }
        stop()
        pendingScrub = false
        let effectiveSoloStem = doc.soundStudio.comparison.active ? nil : doc.soundStudio.soloStem
        let next = Input(doc.scene, solo: doc.soloSound, soloStem: effectiveSoloStem, assets: doc.assets)
        if next != input || (doc.soundStudio.comparison.active && work != nil) {
            generation += 1
            work?.cancel()
            work = nil
            doc.preparingAudio = false
        }
        if next != input {
            stream = nil
            player = nil
            mix = nil
            input = next
        }
        if doc.soundStudio.comparison.active {
            guard doc.soundStudio.comparisonController?.isReady == true else {
                refreshMeterStatus()
                return
            }
            if doc.playing && doc.rate == 1 { play() } else { refreshMeterStatus() }
            return
        }
        guard next.hasAudibleOutput else {
            doc.soundStudio.meter.reset(status: .noAudibleClips)
            return
        }
        if player != nil || stream != nil {
            if doc.playing && doc.rate == 1 { play() } else { refreshMeterStatus() }
        } else if work == nil && (doc.playing || next.scene.duration <= 180) {
            prepare(next)
        } else {
            refreshMeterStatus()
        }
    }

    private func prepare(_ next: Input) {
        guard let doc else { return }
        doc.preparingAudio = true
        doc.soundStudio.meter.reset(status: .preparing)
        let assets = doc.assets, token = generation
        let job = DispatchWorkItem { [weak self] in
            let result = Result<Prepared, Error> {
                if next.scene.duration > 180 {
                    return .streaming(StreamingMonitor(scene: next.scene, assets: assets, soloStem: next.soloStem))
                }
                let (file, missing) = try next.render(assets: assets)
                let player = try AVAudioPlayer(contentsOf: file.url)
                player.isMeteringEnabled = true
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
                    if !doc.playing { self.refreshMeterStatus() }
                } catch {
                    doc.flash("Could not prepare audio · \(error.localizedDescription)")
                    self.refreshMeterStatus()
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
        doc?.soundStudio.comparisonController?.pause()
        refreshMeterStatus()
    }

    private func refreshMeterStatus() {
        guard let doc else { return }
        if doc.preparingAudio || doc.soundStudio.comparison.preparing {
            doc.soundStudio.meter.reset(status: .preparing)
        } else if doc.monitorVolume <= 0.001 {
            doc.soundStudio.meter.reset(status: .muted)
        } else if input?.hasAudibleOutput == false && !doc.soundStudio.comparison.active {
            doc.soundStudio.meter.reset(status: .noAudibleClips)
        } else if !doc.playing {
            doc.soundStudio.meter.reset(status: .paused)
        }
    }

    private func scrub() {
        guard let doc else { return }
        if doc.soundStudio.comparison.active {
            guard let comparison = doc.soundStudio.comparisonController, comparison.isReady else { return }
            let now = CACurrentMediaTime()
            guard now - lastScrub > 0.055 else { return }
            lastScrub = now
            stop()
            comparison.play(at: doc.time, level: 0.65)
            scheduleScrubEnd()
            return
        }
        guard let input, input.hasAudibleOutput else { return }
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
        scheduleScrubEnd()
    }

    private func scheduleScrubEnd() {
        let end = Timer(timeInterval: 0.085, repeats: false) { [weak self] _ in self?.stop() }
        timer = end
        RunLoop.main.add(end, forMode: .common)
    }

    private func play() {
        guard let doc, doc.playing, doc.rate == 1 else { return }
        if doc.soundStudio.comparison.active {
            guard let comparison = doc.soundStudio.comparisonController, comparison.isReady else { return }
            comparison.play(at: doc.playTime)
        } else if let player {
            player.volume = doc.monitorVolume
            player.currentTime = doc.playTime
            guard player.play() else { doc.flash("Could not start audio playback"); return }
        } else {
            stream?.update(time: doc.playTime, volume: doc.monitorVolume)
        }
        doc.lastTick = CACurrentMediaTime()
        meterTick = 0
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.update() }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func update() {
        guard let doc, doc.playing, doc.rate == 1 else { stop(); return }
        let time = doc.tick()
        guard doc.playing else { stop(); return }

        meterTick += 1
        let sampleMeter = meterTick % 3 == 0  // ~20 Hz metering

        if doc.soundStudio.comparison.active {
            guard let cmp = doc.soundStudio.comparisonController, cmp.isReady else { stop(); return }
            cmp.sync(to: time)
            if sampleMeter {
                if doc.monitorVolume <= 0.001 {
                    doc.soundStudio.meter.reset(status: .muted)
                } else if let m = cmp.sampleMeter() {
                    doc.soundStudio.meter.update(
                        leftDB: m.left, rightDB: m.right, peakLeft: m.peakL, peakRight: m.peakR, status: .playing)
                } else {
                    doc.soundStudio.meter.reset(status: .paused)
                }
            }
            return
        }

        guard let player else {
            stream?.update(time: time, volume: doc.monitorVolume)
            if sampleMeter {
                if doc.monitorVolume <= 0.001 {
                    doc.soundStudio.meter.reset(status: .muted)
                } else if let est = stream?.estimatedLevels(at: time, volume: doc.monitorVolume) {
                    doc.soundStudio.meter.update(
                        leftDB: est.left, rightDB: est.right, peakLeft: est.left, peakRight: est.right,
                        status: .estimated)
                }
            }
            return
        }
        if player.volume != doc.monitorVolume { player.volume = doc.monitorVolume }
        if abs(time - player.currentTime) > 0.06 {
            player.currentTime = time
            if !player.isPlaying { player.play() }
        }
        if sampleMeter {
            if doc.monitorVolume <= 0.001 {
                doc.soundStudio.meter.reset(status: .muted)
            } else {
                player.updateMeters()
                let l = Double(player.averagePower(forChannel: 0))
                let r = Double(player.averagePower(forChannel: player.numberOfChannels > 1 ? 1 : 0))
                let pl = Double(player.peakPower(forChannel: 0))
                let pr = Double(player.peakPower(forChannel: player.numberOfChannels > 1 ? 1 : 0))
                doc.soundStudio.meter.update(
                    leftDB: l, rightDB: r, peakLeft: pl, peakRight: pr, status: .playing)
            }
        }
    }
}
