import ArclightCore
import QuartzCore
import SwiftUI

final class AudioFileCache {
    static let shared = AudioFileCache()
    private static let synchronousLimit = 20.0
    private static let peaksPerSecond = 200.0

    struct Entry { var info: SceneAudio.Info; var peaks: [Float]? }
    private final class Source {
        let revision: AudioFileRevision
        let info: SceneAudio.Info
        var peaks: [Float]?
        var phrases: [ClosedRange<Double>]?
        var pending: Set<PartialKeyPath<Source>> = []

        init(revision: AudioFileRevision, info: SceneAudio.Info) {
            self.revision = revision
            self.info = info
        }
    }

    private var entries: [URL: Source] = [:]
    private(set) var generation = 0
    static let loaded = Notification.Name("arclight.audioPeaksLoaded")

    private func source(_ url: URL) -> Source? {
        guard let revision = AudioFileRevision(url) else {
            entries.removeValue(forKey: url)
            return nil
        }
        if let cached = entries[url], cached.revision == revision { return cached }
        guard let info = SceneAudio.info(url) else { return nil }
        let result = Source(revision: revision, info: info)
        entries[url] = result
        return result
    }

    private static func normalized(_ p: [Float]) -> [Float] {
        let m = max(p.max() ?? 0, 0.05)
        return p.map { $0 / m }
    }

    func entry(_ url: URL, onLoad: @escaping () -> Void) -> Entry? {
        guard let file = source(url) else { return nil }
        let duration = file.info.duration
        let peaks = load(\.peaks, from: file, onLoad: onLoad) {
            let buckets = Int(min(200_000, max(1, duration * Self.peaksPerSecond)))
            return Self.normalized(SceneAudio.peaks(url, buckets: buckets))
        }
        return Entry(info: file.info, peaks: peaks)
    }

    func speech(in scene: ArclightCore.Scene, assets: URL?, onLoad: @escaping () -> Void) -> [ClosedRange<Double>] {
        guard let ref = SoundAudit.speechReference(in: scene) else { return [] }
        let url = SceneAudio.url(ref, assets: assets)
        guard let file = source(url),
            file.info.duration <= Self.synchronousLimit || SceneAudio.needsSpeech(scene)
        else { return [] }
        let phrases = load(\.phrases, from: file, onLoad: onLoad) { SoundAudit.sourcePhrases(url) }
        guard let phrases else {
            _ = StemPeakUpdates.shared.generation
            return []
        }
        let clip = AudioClip(ref, fileDuration: file.info.duration, sceneDuration: scene.duration)
        return SoundAudit.speechPhrases(in: clip, source: phrases)
    }

    /// Decode each long source once per measurement. The weak capture prevents
    /// late work from being applied to a replacement at the same path.
    private func load<Value: Sendable>(
        _ field: ReferenceWritableKeyPath<Source, Value?>, from file: Source, onLoad: @escaping () -> Void,
        compute: @escaping () -> Value
    ) -> Value? {
        if let hit = file[keyPath: field] { return hit }
        if file.info.duration <= Self.synchronousLimit {
            let value = compute()
            file[keyPath: field] = value
            return value
        }
        guard file.pending.insert(field).inserted else { return nil }
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak file] in
            let value = compute()
            DispatchQueue.main.async { [weak self, weak file] in
                guard let self, let file else { return }
                file[keyPath: field] = value
                file.pending.remove(field)
                generation += 1
                onLoad()
                NotificationCenter.default.post(name: Self.loaded, object: nil)
            }
        }
        return nil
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
}
