import Foundation

public enum SoundSyncMeasure {
    /// Measure sync against the isolated rendered audio of the requested audible clips.
    public static func evaluate(
        _ request: SoundSync, scene: Scene, rendered: SceneMix.Rendered, assets: URL? = nil
    ) throws -> SoundSyncReport {
        for (index, t) in request.times.enumerated() {
            guard t <= scene.duration + 1e-6 else {
                throw ModelError.invalid(
                    "sync.times[\(index)] \(Format.number(t))s is outside scene '\(scene.id)' (0–\(Format.number(scene.duration))s)."
                )
            }
        }
        let tolerance = request.toleranceSeconds
        // Keep a fixed diagnostic margin around the contact series so a gross lag
        // (e.g. 410 ms) inside the relevant window is still reported as an extra attack.
        let context = max(tolerance, 0.5)
        let relStart = max(0, (request.times.first ?? 0) - context)
        let relEnd = min(scene.duration, (request.times.last ?? 0) + context)
        guard relEnd >= relStart else {
            throw ModelError.invalid("sync has an empty relevant window in scene '\(scene.id)'.")
        }
        let span = relEnd - relStart
        guard span <= SoundSync.maxWindowSeconds else {
            throw ModelError.invalid(
                "sync relevant window spans \(Format.number(span.rounded(places: 1)))s; the maximum is \(Format.number(SoundSync.maxWindowSeconds))s. Split the contacts or measure a shorter passage."
            )
        }

        let selectedStems = try selectedStems(request, scene: scene, rendered: rendered)

        let rate = Stereo.rate
        let preRoll = 0.1, postRoll = 0.1
        let analysisStart = max(0, relStart - preRoll)
        let analysisEnd = min(scene.duration, relEnd + postRoll)
        let sceneSamples = Int((scene.duration * rate).rounded())
        let startSample = max(0, Int((analysisStart * rate).rounded()))
        let endSample = min(sceneSamples, Int((analysisEnd * rate).rounded()))
        guard endSample > startSample else {
            return SoundSyncReport(
                contacts: request.times.map { .init(time: $0) }, attacks: [], extraAttacks: [], ids: request.ids,
                toleranceMs: request.toleranceMs, window: relStart...relEnd)
        }
        var isolated = Stereo(count: endSample - startSample)
        for stem in selectedStems { isolated.add(stem.audio, at: stem.start - startSample) }
        let suppressedStarts = continuationBoundaries(selectedStems)
        let baseTime = Double(startSample) / rate
        let detected = detectAttacks(in: isolated, baseTime: baseTime, suppressedStarts: suppressedStarts)
        let attacks = detected.filter { $0 >= relStart - 1e-6 && $0 <= relEnd + 1e-6 }
        return match(request, attacks: attacks, window: relStart...relEnd)
    }

    private static func selectedStems(
        _ request: SoundSync, scene: Scene, rendered: SceneMix.Rendered
    ) throws -> [SceneMix.Stem] {
        let all = Dictionary(grouping: scene.audioDiagnostics, by: \.id)
        let audible = Dictionary(grouping: scene.resolvedAudibleClips()) { $0.ref.mixID(isReference: $0.isReference) }
        var selectedSources: Set<String> = []
        for id in request.ids {
            guard let diagnostics = all[id] else {
                throw ModelError.invalid("sync.ids: '\(id)' is not a clip in scene '\(scene.id)'.")
            }
            guard let clips = audible[id], !clips.isEmpty else {
                if diagnostics.contains(where: \.muted) {
                    throw ModelError.invalid(
                        "sync.ids: '\(id)' is muted in scene '\(scene.id)'; select only audible clips.")
                }
                if diagnostics.contains(where: \.intensityExcluded) {
                    throw ModelError.invalid(
                        "sync.ids: '\(id)' is excluded by sound intensity in scene '\(scene.id)'; select only audible clips."
                    )
                }
                if diagnostics.contains(where: { $0.src.isEmpty }) {
                    throw ModelError.invalid("sync.ids: '\(id)' has no audio source in scene '\(scene.id)'.")
                }
                throw ModelError.invalid("sync.ids: '\(id)' is not audible in scene '\(scene.id)'.")
            }
            selectedSources.formUnion(clips.map(\.ref.src))
        }
        let missing = rendered.missing.filter { selectedSources.contains($0) }
        if !missing.isEmpty {
            throw ModelError.invalid(
                "sync: selected clip audio is missing or unreadable: \(missing.joined(separator: ", "))."
            )
        }
        let selectedIDs = Set(request.ids)
        let selectedStems = rendered.stems.filter { selectedIDs.contains($0.id) }
        let presentIDs = Set(selectedStems.map(\.id))
        for id in request.ids where !presentIDs.contains(id) {
            throw ModelError.invalid(
                "sync.ids: '\(id)' has no audible audio in scene '\(scene.id)' at the scene time range."
            )
        }
        return selectedStems
    }
}
