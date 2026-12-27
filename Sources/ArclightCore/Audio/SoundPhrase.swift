import ArclightPrompts
import Foundation

/// Performance instructions accompany the printed WAV for later revisions. Playback always
/// uses the WAV and never executes a recipe from an opened document.
public struct SoundPhrase: Codable, Equatable, Sendable {
    public static let maximumNotes = 256

    public let voice: String?
    public let sample: String?
    public let slice: [Double]?
    public let bpm: Double?
    public let notes: [[Double]]
    public let texture: SoundTexture?
    public let dynamics: [[Double]]?
    public let effort: Double?
    public let glideMs: Double?
    public let legato: Bool?
    public let translate: String?
    public let seed: Int?

    public init(
        voice: String? = nil, sample: String? = nil, slice: [Double]? = nil, bpm: Double? = nil, notes: [[Double]],
        texture: SoundTexture? = nil, dynamics: [[Double]]? = nil, effort: Double? = nil, glideMs: Double? = nil,
        legato: Bool? = nil, translate: String? = nil, seed: Int? = nil
    ) {
        self.voice = voice
        self.sample = sample
        self.slice = slice
        self.bpm = bpm
        self.notes = notes
        self.texture = texture
        self.dynamics = dynamics
        self.effort = effort
        self.glideMs = glideMs
        self.legato = legato
        self.translate = translate
        self.seed = seed
    }

    package var hasValidTempo: Bool { bpm.map { (25...320).contains($0) } ?? true }
    package var secondsPerUnit: Double { bpm.map { 60 / $0 } ?? 1 }

    /// Map stored attacks onto the caller's half-open scene window. Reports use
    /// sample-aligned boundaries, while seeking uses the actual clip edges.
    /// Keep source order and simultaneous notes until a caller asks for a set.
    package func scheduledStarts(
        in clip: AudioClip, from start: Double, to end: Double, rate: Double = 1, limit: Int = .max
    ) -> [Double] {
        scheduledAttacks(in: clip, from: start, to: end, rate: rate, limit: limit) { time, _ in time }
    }

    func scheduledAttacks<T>(
        in clip: AudioClip, from start: Double, to end: Double, rate: Double = 1, limit: Int,
        _ transform: (Double, [Double]) -> T?
    ) -> [T] {
        let unit = secondsPerUnit / rate
        guard unit.isFinite, unit > 0, end > start, limit > 0 else { return [] }
        return notes.prefix(limit).compactMap { note in
            guard let beat = note.first else { return nil }
            let time = clip.offset + beat * unit - clip.trim
            return time >= start && time < end ? transform(time, note) : nil
        }
    }

    /// Map a note's peak dBFS (−40…−4) onto a continuous effort 0…1.
    public static func effort(forPeakDB db: Double) -> Double {
        min(1, max(0, (db + 40) / 36))
    }

    public func render(resolvedSample: URL? = nil, available: Double) throws -> Stereo {
        if let texture {
            guard available.isFinite, available > 0, bpm == nil, notes.isEmpty,
                sample != nil || voice?.hasPrefix("foley-") == true || voice.flatMap(MotionRecording.find) != nil,
                let take = try takes(resolvedSample: resolvedSample).first
            else {
                throw ModelError.invalid(
                    "Use texture with a Foley or motion voice or sample and slice, without notes or bpm.")
            }
            try validatePerformance()
            let dynCurve = try parsedDynamics(unit: 1, available: min(available, 30))
            let audio = try texture.render(load(take.url), available: available, dynamics: dynCurve)
            let peak = audio.peak
            guard peak > 0.00001, peak.isFinite else {
                throw ModelError.invalid("Silent texture. Check source, pressure and dynamics.")
            }
            return audio
        }
        guard available.isFinite, available > 0, (1...Self.maximumNotes).contains(notes.count),
            hasValidTempo
        else {
            throw ModelError.invalid(
                "A phrase needs 1…\(Self.maximumNotes) notes (received \(notes.count)), room to play and optional bpm 25…320."
            )
        }
        try validatePerformance()
        let unit = secondsPerUnit
        let dynCurve = try parsedDynamics(unit: unit, available: min(available, 60))
        let namedVoice = sample == nil && slice == nil ? voice : nil
        let builtIn = namedVoice.flatMap(BuiltInVoice.init)
        let takes = builtIn == nil ? try takes(resolvedSample: resolvedSample) : []
        let events = try prepareNotes(unit: unit, available: min(available, 60), voice: builtIn, takes: takes)
        let limit = Int((min(available, 60) * Stereo.rate).rounded())
        var output = try renderNotes(events, voice: builtIn, takes: takes, limit: limit)
        output.applyDynamics(dynCurve)
        let peak = output.peak
        guard peak > 0.00001, peak.isFinite else {
            throw ModelError.invalid("Silent phrase. Check gate and contact.")
        }
        return peak > SceneMix.ceiling ? SceneMix.master(output) : output
    }

    private func validatePerformance() throws {
        if let effort, !(effort.isFinite && (0...1).contains(effort)) {
            throw ModelError.invalid("effort needs 0…1.")
        }
        if let glideMs, !(glideMs.isFinite && (0...2000).contains(glideMs)) {
            throw ModelError.invalid("glideMs needs 0…2000 ms.")
        }
        if let translate, translate != "small" {
            throw ModelError.invalid("translate supports only \"small\".")
        }
    }

    private func parsedDynamics(unit: Double, available: Double) throws -> [(Double, Double)] {
        guard let dynamics else { return [] }
        guard (2...48).contains(dynamics.count) else {
            throw ModelError.invalid("dynamics needs 2…48 [time, level] points (level 0…2).")
        }
        var points: [(Double, Double)] = []
        var prev = -1.0
        for p in dynamics {
            guard p.count == 2, p.allSatisfy(\.isFinite), p[0] >= 0, p[0] > prev,
                p[0] * unit <= available + 0.001, (0...2).contains(p[1])
            else {
                throw ModelError.invalid("dynamics needs increasing [time, level 0…2] inside the phrase.")
            }
            prev = p[0]
            points.append((p[0] * unit, p[1]))
        }
        return points
    }

    public static func printAsset(_ audio: Stereo, id: String, store: ProjectStore) throws -> String {
        try store.printSounds([SoundPrint(id: id, audio: audio)])[0]
    }
}
