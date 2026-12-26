import Accelerate
import ArclightCore
import Foundation

/// A second sampling pass centered on what reaches the mix. A stem may have a long
/// silent lead-in, and an animation can happen entirely between overview frames.
enum CutPerformance {
    struct Contact {
        let time: Double
        let source: String
        let frames: [Double]

        var note: String {
            "Close view around a prominent Foley attack (\(source) near \(Format.number(time))s). Follow the approach, contact and response. Does the sound belong to the cause you see? Check the weight and tail in motion before changing sync."
        }
    }

    private static func name(_ stem: SceneMix.Stem) -> String {
        String(stem.id.prefix(52)).split(whereSeparator: { $0.isNewline }).joined(separator: " ")
    }

    /// Highest-energy 40 ms rise in a non-reference effects stem. Measure post-FX
    /// samples, not file offsets or note velocities. This locates a listen, not an error.
    static func contact(_ scene: Scene, stems: [SceneMix.Stem], fps: Double) -> Contact? {
        guard scene.duration >= 1, fps.isFinite, (1...240).contains(fps),
            scene.nodes.contains(where: { ($0.start ?? 0) > 0 || $0.props.values.contains(where: \.isAnimated) })
        else { return nil }
        let bin = Int(Stereo.rate * 0.04)
        var best: (Float, Double, String)?
        for stem in stems where !stem.isReference && (stem.ref.role ?? "sfx") == "sfx" {
            var previous: Float = 0
            for i in stride(from: 0, to: stem.audio.count, by: bin) {
                let chunk = i..<min(stem.audio.count, i + bin)
                let power =
                    (vDSP.sumOfSquares(stem.audio.l[chunk]) + vDSP.sumOfSquares(stem.audio.r[chunk]))
                    / Float(2 * bin)
                defer { previous = power }
                guard power > max(1e-6, previous * 4), power > (best?.0 ?? 0) else { continue }
                let t = Double(stem.start + i + chunk.count / 2) / Stereo.rate
                best = (power, t, name(stem))
            }
        }
        guard let (_, time, source) = best else { return nil }
        let last = ceil(scene.duration * fps) - 1
        let frames = [-0.24, -0.09, -1 / fps, 0, 1 / fps, 0.12, 0.36].map {
            min(last, max(0, ((time + $0) * fps).rounded())) / fps
        }
        let unique = Set(frames).sorted()
        guard unique.count >= 3 else { return nil }
        return Contact(time: time, source: source, frames: unique)
    }

    /// A single printed file can contain many identical strikes. Count distinct
    /// scheduled attacks with nearby signal, respecting trims, rate and dynamics.
    static func repeatedPart(_ stems: [SceneMix.Stem], canListen: Bool) -> String? {
        var best: (Int, String, Double, Double)?
        for stem in stems where !stem.isReference && ["music", "sfx"].contains(stem.ref.role ?? "sfx") {
            let ref = stem.ref
            guard ref.reverse != true, ref.loop != true, let phrase = ref.phrase,
                (5...SoundPhrase.maximumNotes).contains(phrase.notes.count),
                phrase.texture == nil, phrase.bpm.map({ (25...320).contains($0) }) ?? true
            else { continue }
            let unit = (phrase.bpm.map { 60 / $0 } ?? 1) / (ClipFX(ref)?.rate ?? 1)
            var strikes: [[Double]: Set<Int>] = [:]
            for row in phrase.notes where (3...6).contains(row.count) && row.allSatisfy(\.isFinite) {
                let time = stem.clip.offset - stem.clip.trim + row[0] * unit
                guard time >= stem.clip.audibleStart, time < stem.clip.audibleEnd, time < 180 else { continue }
                let i = Int((time * Stereo.rate).rounded()) - stem.start
                guard i >= 0, i < stem.audio.count else { continue }
                let range = i..<min(stem.audio.count, i + Int(0.08 * Stereo.rate))
                guard !range.isEmpty,
                    max(vDSP.maximumMagnitude(stem.audio.l[range]), vDSP.maximumMagnitude(stem.audio.r[range])) > 0.001
                else { continue }
                strikes[Array(row.dropFirst()), default: []].insert(i)
            }
            for group in strikes.values where group.count >= 5 {
                guard let first = group.min(), let last = group.max(), group.count > (best?.0 ?? 0) else { continue }
                let start = Double(first + stem.start) / Stereo.rate
                let end = Double(last + stem.start) / Stereo.rate
                guard end - start > 0.5 else { continue }
                best = (group.count, name(stem), start, end)
            }
        }
        guard let (count, part, first, last) = best else { return nil }
        let comparison =
            canListen
            ? "If permitted, try audio_listen with picture and compare:true using recast:{id,voice} or omit:[id] before editing."
            : "Check the timing and variation against the action."
        return
            "\(part) repeats the same written hit \(count) times between \(Format.number(first)) and \(Format.number(last))s. A steady pulse may be intentional. Does the performance follow changes of weight or distance? \(comparison)"
    }
}
