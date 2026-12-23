import AVFoundation
import ArclightCore
import QuartzCore

final class AudioPlayback {
    private static let players = NSMapTable<EditorDocument, AudioPlayback>.weakToStrongObjects()

    static func attach(_ doc: EditorDocument) {
        if players.object(forKey: doc) != nil { return }
        players.setObject(AudioPlayback(doc: doc), forKey: doc)
    }

    static func audition(_ doc: EditorDocument) {
        guard doc.scrubAudio, !doc.playing, doc.monitorVolume > 0,
            let output = players.object(forKey: doc), !doc.monitoredClips.isEmpty
        else { return }
        let now = CACurrentMediaTime()
        guard now - output.lastScrub > 0.055 else { return }
        output.lastScrub = now
        output.stop()
        output.start(scrubAt: doc.time)
    }
    private var lastScrub = 0.0

    private struct PlaybackState: Equatable {
        let clips: [AudioRef]
        let duration: Double
    }

    private final class Voice {
        let player = AVAudioPlayerNode()
        var file: AVAudioFile?
        var fileKey: String?
        var ref: AudioRef?
        var connected = false
    }

    private weak var doc: EditorDocument?
    private let engine = AVAudioEngine()
    private let limiter = AVAudioUnitEffect(
        audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var speech: [ClosedRange<Double>] = []
    private var voices: [Voice] = []
    private var watches: [AnyObject] = []
    private var timer: Timer?
    private var anchorT = 0.0, anchorHost = 0.0
    private var running = false

    private init(doc: EditorDocument) {
        self.doc = doc
        let out = engine.outputNode.inputFormat(forBus: 0)
        if out.sampleRate > 0, out.channelCount == 2 {
            engine.attach(limiter)
            engine.connect(engine.mainMixerNode, to: limiter, format: out)
            engine.connect(limiter, to: engine.outputNode, format: out)
        }
        watches = [
            Watch({ [weak doc] in doc?.playing }) { [weak self] in self?.sync(restart: false) },
            Watch({ [weak doc] in doc?.rate }) { [weak self] in self?.sync(restart: true) },
            Watch({ [weak doc] in doc.map { PlaybackState(clips: $0.monitoredClips, duration: $0.scene.duration) } }
            ) {
                [weak self] in self?.sync(restart: true)
            },
            Watch({ [weak doc] in doc?.workArea }) { [weak self] in self?.sync(restart: true) },
        ]
    }

    deinit {
        timer?.invalidate()
        for v in voices { v.player.stop() }
        engine.stop()
    }

    private var shouldPlay: Bool {
        guard let doc, doc.playing, doc.rate == 1, !doc.monitoredClips.isEmpty else { return false }
        return true
    }

    private func sync(restart: Bool) {
        if shouldPlay {
            if !running || restart { start() }
        } else if running {
            stop()
        }
    }

    private func load(_ v: Voice, _ ref: AudioRef) -> AVAudioFile? {
        guard let doc else { return nil }
        let url = SceneAudio.url(ref, assets: doc.assets)
        let stamp = FileStamp.of(url.path)
        let key = "\(url.path)|\(stamp)"
        v.ref = ref
        if key == v.fileKey, let f = v.file { return f }
        v.player.stop()
        v.file = try? AVAudioFile(forReading: url)
        v.fileKey = key
        if let f = v.file {
            if v.connected { engine.disconnectNodeOutput(v.player) }
            engine.connect(v.player, to: engine.mainMixerNode, format: f.processingFormat)
            v.connected = true
        }
        return v.file
    }

    private func clip(_ v: Voice) -> AudioClip? {
        guard let doc, let f = v.file, let ref = v.ref else { return nil }
        let isReference = ref == doc.scene.audio
        return AudioClip(
            ref, fileDuration: Double(f.length) / f.processingFormat.sampleRate, sceneDuration: doc.scene.duration,
            speech: isReference ? [] : speech)
    }

    private func start(scrubAt: Double? = nil) {
        guard let doc else { stop(); return }
        let clips = doc.monitoredClips
        guard !clips.isEmpty else { stop(); return }
        for v in voices { v.player.stop() }
        while voices.count < clips.count {
            let v = Voice()
            engine.attach(v.player)
            voices.append(v)
        }
        while voices.count > clips.count {
            let v = voices.removeLast()
            v.player.stop()
            engine.detach(v.player)
        }
        for (v, ref) in zip(voices, clips) { _ = load(v, ref) }
        speech = SceneAudio.speech(doc.scene, assets: doc.assets)
        guard voices.contains(where: { $0.file != nil }) else { stop(); return }
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { running = false; return }
        }
        engine.mainMixerNode.outputVolume = doc.monitorVolume
        let t = scrubAt ?? doc.playTime
        let until: Double
        if scrubAt != nil {
            until = min(doc.scene.duration, t + 0.085)
        } else {
            until = doc.workArea.map { min($0.upperBound, doc.scene.duration) } ?? doc.scene.duration
            anchorT = t; anchorHost = CACurrentMediaTime()
            running = true
            startTimer()
        }
        let now = mach_absolute_time()
        for v in voices {
            guard let f = v.file, let c = clip(v), let seg = c.segment(from: t, until: until),
                let fr = AudioClip.frames(seg, sampleRate: f.processingFormat.sampleRate, fileFrames: f.length)
            else { continue }
            v.player.volume = Self.scheduledGain(c, at: t) * (scrubAt == nil ? 1 : 0.65)
            v.player.pan = Float(c.pan)
            v.player.scheduleSegment(f, startingFrame: fr.start, frameCount: AVAudioFrameCount(fr.count), at: nil)
            let when = now + AVAudioTime.hostTime(forSeconds: seg.delay)
            v.player.play(at: seg.delay > 0.001 ? AVAudioTime(hostTime: when) : nil)
        }
    }

    private func stop() {
        for v in voices { v.player.stop() }
        running = false
        timer?.invalidate(); timer = nil
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.update() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // The player is already scheduled on the audio clock. Silencing it before
    // its start can erase a short transient until the next display tick.
    static func scheduledGain(_ clip: AudioClip, at t: Double) -> Float {
        Float(clip.envelope(at: max(clip.audibleStart, t)))
    }

    private func update() {
        guard running, let doc else { return }
        if doc.playing { _ = doc.tick() }
        guard doc.playing else { return }
        if engine.mainMixerNode.outputVolume != doc.monitorVolume {
            engine.mainMixerNode.outputVolume = doc.monitorVolume
        }
        let expected = anchorT + (CACurrentMediaTime() - anchorHost)
        if abs(doc.playTime - expected) > 0.06 { start(); return }
        for v in voices {
            if let c = clip(v) { v.player.volume = Self.scheduledGain(c, at: doc.playTime) }
        }
    }
}
