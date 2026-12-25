import ArclightCore
import QuartzCore
import SwiftUI

final class AudioFileCache {
    static let shared = AudioFileCache()
    private static let peaksPerSecond = 200.0

    struct Entry { var info: SceneAudio.Info; var peaks: [Float]? }
    private var entries: [String: Entry] = [:]
    private(set) var generation = 0
    static let loaded = Notification.Name("arclight.audioPeaksLoaded")
    private var loading: Set<String> = []

    private func key(_ url: URL) -> String {
        let stamp = FileStamp.of(url.path)
        return "\(url.path)|\(stamp)"
    }

    private static func normalized(_ p: [Float]) -> [Float] {
        let m = max(p.max() ?? 0, 0.05)
        return p.map { $0 / m }
    }

    func entry(_ url: URL, onLoad: @escaping () -> Void) -> Entry? {
        let k = key(url)
        if let e = entries[k], e.peaks != nil { return e }
        if entries[k] == nil {
            guard let info = SceneAudio.info(url) else { return nil }
            entries[k] = Entry(info: info, peaks: nil)
        }
        if !loading.contains(k), let info = entries[k]?.info {
            let buckets = max(1, min(200_000, Int(info.duration * Self.peaksPerSecond)))
            if info.duration <= 20 {
                entries[k]?.peaks = Self.normalized(SceneAudio.peaks(url, buckets: buckets))
                return entries[k]
            }
            loading.insert(k)
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Self.normalized(SceneAudio.peaks(url, buckets: buckets))
                DispatchQueue.main.async {
                    self.entries[k]?.peaks = p
                    self.loading.remove(k)
                    self.generation += 1
                    onLoad()
                    NotificationCenter.default.post(name: Self.loaded, object: nil)
                }
            }
        }
        return entries[k]
    }
}

extension EditorDocument {
    func audioClip(onLoad: @escaping () -> Void = {}) -> (clip: AudioClip, ref: AudioRef, entry: AudioFileCache.Entry)?
    {
        guard let a = scene.audio else { return nil }
        let key = LaneMemo.key([a], duration: scene.duration, assets: assets)
        if let m = laneMemo.audio, m.key == key { return m.value }
        let v: (clip: AudioClip, ref: AudioRef, entry: AudioFileCache.Entry)? = {
            guard let e = AudioFileCache.shared.entry(SceneAudio.url(a, assets: assets), onLoad: onLoad) else {
                return nil
            }
            return (AudioClip(a, fileDuration: e.info.duration, sceneDuration: scene.duration), a, e)
        }()
        laneMemo.audio = (key, v)
        return v
    }
}

final class LaneMemo {
    struct Key: Equatable {
        var refs: [AudioRef]
        var duration: Double
        var assets: String
        var generation: Int
        var slot: Int
    }

    static func key(_ refs: [AudioRef], duration: Double, assets: URL?) -> Key {
        Key(
            refs: refs, duration: duration, assets: assets?.path ?? "", generation: AudioFileCache.shared.generation,
            slot: Int(CACurrentMediaTime() / 2))
    }

    var audio: (key: Key, value: (clip: AudioClip, ref: AudioRef, entry: AudioFileCache.Entry)?)?
    var sounds: [String: (key: Key, value: [EditorDocument.SoundRow])] = [:]
    var speech: [String: [ClosedRange<Double>]] = [:]
}
