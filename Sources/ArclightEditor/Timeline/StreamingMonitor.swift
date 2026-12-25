import AVFoundation
import ArclightCore
import QuartzCore

/// A full PCM mix of an hours-long timeline can exceed RAM. Keep sources
/// on disk and open only the clips around the playhead for long scenes.
final class StreamingMonitor {
    struct Source {
        let url: URL
        let clip: AudioClip
        let stemGain: Double
    }

    private let sources: [Source]
    private var voices: [Int: AVAudioPlayer] = [:]
    private var anchor: Double?
    private(set) var missing = false

    init(scene: Scene, assets: URL, soloStem: SoundStemRole? = nil) {
        let speech = SceneAudio.speech(scene, assets: assets)
        var entries: [Source] = []
        var durations: [URL: Double] = [:]
        for entry in scene.resolvedAudibleClips(soloRole: soloStem) {
            let ref = entry.ref
            let url = SceneAudio.url(ref, assets: assets)
            guard let duration = durations[url] ?? SceneAudio.info(url)?.duration else { missing = true; continue }
            durations[url] = duration
            let clip = AudioClip(
                ref, fileDuration: duration, sceneDuration: scene.duration, speech: entry.isReference ? [] : speech)
            entries.append(Source(url: url, clip: clip, stemGain: entry.stemGain))
        }
        sources = entries
    }

    func pause() {
        for player in voices.values { player.stop() }
        voices.removeAll()
        anchor = nil
    }

    func update(time: Double, volume: Float) {
        let origin = CACurrentMediaTime() - time
        if let anchor, abs(anchor - origin) > 0.06 { pause() }
        if anchor == nil { anchor = origin }
        for (i, source) in sources.enumerated() {
            let clip = source.clip
            guard clip.audibleStart <= time + 0.25, time < clip.audibleEnd else {
                voices.removeValue(forKey: i)?.stop()
                continue
            }
            let gain = Float(clip.envelope(at: max(time, clip.audibleStart)) * source.stemGain) * volume
            if let player = voices[i] {
                player.volume = gain
            } else if let player = try? AVAudioPlayer(contentsOf: source.url) {
                player.pan = Float(clip.pan)
                player.volume = gain
                player.currentTime = clip.filePosition(at: max(time, clip.audibleStart))
                player.prepareToPlay()
                let delay = max(0, clip.audibleStart - time)
                player.play(atTime: player.deviceCurrentTime + delay)
                voices[i] = player
            }
        }
    }

    /// Estimate stereo output level in dBFS from currently active voices and their envelopes.
    func estimatedLevels(at time: Double, volume: Float) -> (left: Double, right: Double) {
        var sumL = 0.0
        var sumR = 0.0
        for source in sources {
            let c = source.clip
            guard time >= c.audibleStart, time < c.audibleEnd else { continue }
            let env = c.envelope(at: time) * source.stemGain * Double(volume)
            let pan = c.panGains
            sumL += env * pan.l * 0.25
            sumR += env * pan.r * 0.25
        }
        let lDB = sumL > 1e-4 ? 20 * log10(min(1.5, sumL)) : -60
        let rDB = sumR > 1e-4 ? 20 * log10(min(1.5, sumR)) : -60
        return (lDB, rDB)
    }
}
