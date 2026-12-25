import Foundation

// Project-level sound for joined exports: scene audio with opt-in tails that ring across cuts,
// smooth boundary fades, and a project soundtrack (voice/music/ambience/sfx) placed on the
// absolute joined timeline. Opt-in via Project.soundTail / Project.soundtrack; when both are
// absent the exporter keeps its legacy per-scene mix so old projects are unchanged.
public enum ProjectSound {
    public static let roles = ["voice", "music", "ambience", "sfx"]

    // Gentle level defaults so a bed sits under narration without the user tuning every clip.
    // Only applied when a soundtrack clip has no explicit gain.
    public static func roleGain(_ role: String?) -> Double {
        switch role {
        case "music": return 0.6
        case "ambience": return 0.45
        case "sfx": return 0.9
        default: return 1.0
        }
    }

    public struct Plan: Sendable {
        public var tail: Double
        public var soundtrack: [AudioRef]
        public var enabled: Bool { tail > 0 || !soundtrack.isEmpty }
    }

    public static func plan(_ project: Project) -> Plan {
        let tail = min(10, max(0, project.soundTail ?? 0))
        let tracks = (project.soundtrack ?? []).filter { $0.mute != true && !$0.src.isEmpty }
        return Plan(tail: tail, soundtrack: tracks)
    }

    public static let boundaryFade = 0.03

    /// Shared by movie export and the agent's joined measurement. Projects without
    /// a soundtrack or tails keep their original per-scene mastering and frame padding.
    public static func exportMix(
        scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) throws -> Stereo? {
        guard counts.count == scenes.count, fps > 0 else { return nil }
        if plan(project).enabled {
            return try checkedMix(scenes: scenes, counts: counts, fps: fps, project: project, assets: assets)
        }
        guard scenes.contains(where: { !$0.audibleClips.isEmpty }) else { return nil }
        var mix = Stereo(count: 0)
        var any = false
        for (n, sc) in scenes.enumerated() {
            let len = Int((Double(counts[n]) / fps * Stereo.rate).rounded())
            var part = Stereo(count: len)
            if !sc.audibleClips.isEmpty {
                let rendered = try SceneMix.checkedRender(sc, assets: assets)
                if !rendered.stems.isEmpty {
                    any = true
                    let m = SceneMix.master(rendered.mix, loudness: sc.loudness)
                    let k = min(len, m.count)
                    part.l.replaceSubrange(0..<k, with: m.l[..<k])
                    part.r.replaceSubrange(0..<k, with: m.r[..<k])
                }
            }
            mix.l += part.l; mix.r += part.r
        }
        return any ? mix : nil
    }

    // Builds the mastered joined mix on the absolute timeline, or nil when nothing is audible.
    // `counts` are the per-scene video frame counts; `fps` the joined frame rate. The mix runs
    // tail seconds past the last video frame so the final scene can ring out.
    public static func joined(
        scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) -> Stereo? {
        try? checkedMix(scenes: scenes, counts: counts, fps: fps, project: project, assets: assets)
    }

    public static func checkedMix(
        scenes: [Scene], counts: [Int], fps: Double, project: Project, assets: URL?
    ) throws -> Stereo? {
        try project.validateSoundtrack()
        let p = plan(project)
        for track in p.soundtrack {
            guard let assets, PathGuard.isInside(assets, root: assets.deletingLastPathComponent()),
                PathGuard.isInside(assets.appendingPathComponent(track.src), root: assets)
            else { throw ModelError.invalid("Unsafe soundtrack source: " + track.src) }
        }
        guard p.enabled, !scenes.isEmpty, counts.count == scenes.count, fps > 0 else { return nil }
        let rate = Stereo.rate
        var offsets: [Int] = []
        var frames = 0
        for c in counts {
            offsets.append(Int((Double(frames) / fps * rate).rounded()))
            frames += c
        }
        let tailSamples = Int((p.tail * rate).rounded())
        let total = Int((Double(frames) / fps * rate).rounded()) + tailSamples
        guard total > 0 else { return nil }
        var mix = Stereo(count: total)
        var any = false
        let fadeSamples = Int((boundaryFade * rate).rounded())

        for (n, sc) in scenes.enumerated() {
            guard !sc.audibleClips.isEmpty else { continue }
            var ext = sc
            if p.tail > 0 { ext.duration = sc.duration + p.tail }
            let rendered = try SceneMix.checkedRender(ext, assets: assets)
            guard !rendered.stems.isEmpty else { continue }
            any = true
            var part = SceneMix.master(rendered.mix, loudness: sc.loudness)
            if p.tail > 0 {
                let body = min(part.count, Int((sc.duration * rate).rounded()))
                fadeOutTail(&part, from: body)
            }
            if n > 0 { fadeIn(&part, length: fadeSamples) }
            let off = offsets[n]
            let k = min(part.count, total - off)
            guard k > 0 else { continue }
            for i in 0..<k {
                mix.l[off + i] += part.l[i]
                mix.r[off + i] += part.r[i]
            }
        }

        let seconds = Double(total) / rate
        let speech: [ClosedRange<Double>] =
            p.soundtrack.contains { ($0.duck ?? 0) > 0 }
            ? p.soundtrack.filter { $0.role == "voice" }.flatMap { voice -> [ClosedRange<Double>] in
                var track = Scene(id: "narration", duration: seconds)
                track.audio = voice
                return SoundAudit.speechPhrases(track, assets: assets)
            } : []
        for ref in p.soundtrack {
            let url = SceneAudio.url(ref, assets: assets)
            guard let file = try? Stereo.read(url), file.count > 0 else {
                throw ModelError.invalid("Unreadable soundtrack source: " + ref.src)
            }
            var r = ref
            if r.gain == nil { r.gain = roleGain(r.role) }
            let clip = AudioClip(
                r, fileDuration: file.duration, sceneDuration: seconds, speech: r.role == "voice" ? [] : speech)
            let a = Int((clip.audibleStart * rate).rounded())
            let b = min(total, Int((clip.audibleEnd * rate).rounded()))
            guard b > a else { continue }
            any = true
            let pan = clip.panGains
            if clip.isLooped {
                let trimSamples = max(0, min(file.count, Int((clip.trim * rate).rounded())))
                guard file.count > trimSamples else { continue }
                let fadeSamples = Int((clip.effectiveLoopFade * rate).rounded())
                let relStart = max(0, Int(((clip.audibleStart - clip.offset) * rate).rounded()))
                for i in 0..<(b - a) {
                    let s = AudioClip.sampleLooped(
                        file, trimSamples: trimSamples, sampleIndex: relStart + i, fadeSamples: fadeSamples)
                    let g = Float(clip.envelope(at: Double(a + i) / rate))
                    mix.l[a + i] += s.l * g * Float(pan.l)
                    mix.r[a + i] += s.r * g * Float(pan.r)
                }
            } else {
                let filePos = Int((clip.filePosition(at: clip.audibleStart) * rate).rounded())
                for i in 0..<(b - a) {
                    let j = filePos + i
                    guard j >= 0, j < file.count else { continue }
                    let g = Float(clip.envelope(at: Double(a + i) / rate))
                    mix.l[a + i] += file.l[j] * g * Float(pan.l)
                    mix.r[a + i] += file.r[j] * g * Float(pan.r)
                }
            }
        }

        guard any else { return nil }
        // Limit the sum only; each scene keeps its own loudness target and soundtrack clips keep
        // their own gain, so voice, music and ambience are not normalized to one shared target.
        var out = SceneMix.master(mix, loudness: nil)
        fadeOutTail(&out, from: max(0, out.count - fadeSamples))
        return out
    }

    static func fadeIn(_ s: inout Stereo, length: Int) {
        let n = min(length, s.count)
        guard n > 1 else { return }
        for i in 0..<n {
            let g = Float(0.5 * (1 - cos(.pi * Double(i) / Double(n))))
            s.l[i] *= g; s.r[i] *= g
        }
    }

    static func fadeOutTail(_ s: inout Stereo, from: Int) {
        guard from < s.count else { return }
        let n = s.count - from
        guard n > 1 else { s.l[from] = 0; s.r[from] = 0; return }
        for i in 0..<n {
            let g = Float(0.5 * (1 + cos(.pi * Double(i) / Double(n))))
            s.l[from + i] *= g; s.r[from + i] *= g
        }
    }
}
