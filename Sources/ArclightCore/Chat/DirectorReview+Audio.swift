import Foundation

extension DirectorReview {
    /// Keep the sheet on the scene clock. A project soundtrack lives on the
    /// joined frame clock, independently of scene stem gain, room and intensity.
    static func reviewAudio(scene: Scene, store: ProjectStore) throws -> ReviewAudio {
        let scenes = store.orderedScenes
        let plan = ProjectSound.plan(store.project)
        let timeline = ProjectTimeline(scenes: scenes, fps: scenes.first?.fps ?? store.project.fps)
        let index = scenes.firstIndex { $0.id == scene.id }
        let tracks = index == nil ? [] : plan.soundtrack
        let joinedDuration = timeline.duration + plan.tail
        var audio = ReviewAudio(duration: scene.duration, assets: store.assetsURL, masteredScene: !tracks.isEmpty)
        try audio.collectScene(scene)
        if let index, !tracks.isEmpty {
            let samples = try ProjectSound.SampleTimeline(counts: timeline.counts, fps: timeline.fps)
            try audio.collectSoundtrack(
                tracks, origin: Double(samples.offsets[index]) / Stereo.rate, duration: joinedDuration)
        }
        return audio
    }

    struct ReviewAudio {
        let duration: Double
        let assets: URL
        let masteredScene: Bool
        var stems: [StemSummary] = []
        var rendered: SceneMix.Rendered?

        // Retain at most six minutes of additional lane PCM. Overflow still
        // contributes to the mix, evidence inventory and sheet markers.
        var laneBudget = Int(360 * Stereo.rate)

        mutating func collectScene(_ scene: Scene) throws {
            if duration > 180 {
                for entry in scene.resolvedAudibleClips() {
                    try inspect(
                        entry.ref, origin: 0, clipDuration: duration, isRef: entry.isReference,
                        gain: entry.stemGain, phrases: [])
                }
                return
            }
            var local = SceneMix.render(scene, assets: assets)
            local.stems.removeAll { !($0.audio.peak > 0) }
            for stem in local.stems {
                record(stem, from: Double(stem.start) / Stereo.rate, to: Double(stem.range.upperBound) / Stereo.rate)
            }
            if masteredScene { local.mix = SceneMix.master(local.mix, loudness: scene.loudness) }
            rendered = local
        }

        mutating func collectSoundtrack(_ tracks: [AudioRef], origin: Double, duration: Double) throws {
            let speech = ProjectSound.duckingPhrases(for: tracks, duration: duration, assets: assets)
            for ref in tracks {
                try inspect(
                    ProjectSound.withDefaultGain(ref), origin: origin, clipDuration: duration, isRef: false,
                    gain: 1, phrases: ref.role == "voice" ? [] : speech)
            }
        }

        private mutating func record(_ stem: SceneMix.Stem, from: Double, to: Double) {
            let role = stem.ref.role?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            stems.append(
                StemSummary(
                    id: stem.id, src: stem.ref.src, role: role.isEmpty ? (stem.isReference ? "voice" : "sfx") : role,
                    from: from, to: to, isReference: stem.isReference))
        }

        // Verify long sources one bounded window at a time. Only the first
        // audible window is needed when the scene exceeds the sheet limit.
        private mutating func inspect(
            _ ref: AudioRef, origin: Double, clipDuration: Double, isRef: Bool, gain: Double,
            phrases: [ClosedRange<Double>]
        ) throws {
            let start = ref.offset ?? 0
            guard start < origin + duration, start + (ref.length ?? .infinity) > origin,
                (ref.gain ?? 1) * gain > 0
            else { return }
            guard PathGuard.isInside(assets.appendingPathComponent(ref.src), root: assets) else { return }
            let url = SceneAudio.url(ref, assets: assets)
            guard let info = SceneAudio.info(url), info.duration > 0 else {
                rendered?.missing.append(ref.src)
                return
            }
            let clip = AudioClip(ref, fileDuration: info.duration, sceneDuration: clipDuration, speech: phrases)
            let lo = max(origin, clip.audibleStart), hi = min(origin + duration, clip.audibleEnd)
            guard hi > lo else { return }
            var cursor = rendered == nil ? lo : origin
            while cursor < hi {
                try Task.checkCancellation()
                let stop = min(cursor + 180, origin + duration)
                guard
                    let stem = SceneMix.windowStem(
                        ref, clip: clip, url: url, from: cursor, to: stop, isRef: isRef, gain: gain)
                else {
                    rendered?.missing.append(ref.src)
                    return
                }
                if stem.audio.peak > 0 {
                    record(stem, from: lo - origin, to: hi - origin)
                    if rendered != nil {
                        if stem.audio.count <= laneBudget {
                            rendered?.stems.append(stem)
                            laneBudget -= stem.audio.count
                        } else {
                            laneBudget = 0
                        }
                        rendered?.mix.add(stem.audio, at: stem.start)
                    }
                    return
                }
                cursor = stop
            }
        }
    }
}
