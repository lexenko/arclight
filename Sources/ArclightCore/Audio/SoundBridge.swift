import Foundation

/// Joined-timeline J-cut/L-cut geometry and safe soundtrack upserts. A bridge clip lives on the
/// absolute project soundtrack so an incoming sound can lead a scene boundary and an outgoing
/// sound can carry across it without scene-local truncation.
public enum SoundBridge {
    public struct Cut: Equatable, Sendable {
        public var scene: String
        public var index: Int
        /// Frames of every scene before the cut.
        public var prefixFrames: Int
        /// Cut position in samples at 48 kHz on the joined timeline.
        public var sample: Int
        public var time: Double
    }

    public struct Placement: Equatable, Sendable {
        public var id: String
        public var isIncoming: Bool
        public var offset: Double
        public var offsetSample: Int
        public var length: Double?
        /// Audible end on the joined timeline, capped by the available source.
        public var end: Double
        public var endSample: Int
        /// Absolute joined time where an aligned contact lands.
        public var contact: Double?
        /// Processed source pre-roll before the aligned contact.
        public var preRoll: Double?
        /// How early the incoming sound starts before the cut.
        public var lead: Double?
        /// How long the outgoing sound carries past the cut, including its release.
        public var tail: Double?
        /// Natural source left after the outgoing L-cut end.
        public var truncation: Double?
        /// Source shortfall when the take cannot reach the requested L-cut end.
        public var shortfall: Double?
        /// Seconds skipped because the placement begins before timeline zero.
        public var skipped: Double
    }

    /// Resolves a `<sceneId>.in` cut sample from the actual joined path: frame-accurate scene
    /// counts converted once to 48 kHz (`legacy: false`), or summed per-scene rounded samples.
    public static func cut(scenes: [Scene], fps: Double, before sceneID: String, legacy: Bool = false) throws -> Cut {
        guard fps.isFinite, fps > 0 else { throw ModelError.invalid("fps must be > 0") }
        guard let index = scenes.firstIndex(where: { $0.id == sceneID }) else {
            throw ModelError.notFound("scene '\(sceneID)'")
        }
        guard index > 0 else {
            throw ModelError.invalid("Cut '\(sceneID).in' has no preceding scene to bridge from.")
        }
        var frames = 0
        var legacySamples = 0
        for scene in scenes[..<index] {
            let count = max(1, Int((scene.duration * fps).rounded(.up)))
            frames += count
            legacySamples += Int((Double(count) / fps * Stereo.rate).rounded())
        }
        let sample = legacy ? legacySamples : Int((Double(frames) / fps * Stereo.rate).rounded())
        return Cut(
            scene: sceneID, index: index, prefixFrames: frames, sample: sample, time: Double(sample) / Stereo.rate)
    }

    /// J-cut: places an incoming clip so it starts `leadMs` before the cut. With `contact` the
    /// source's attack sample lands on the cut minus the lead, using the `contact/rate − trim`
    /// convention; pre-roll before the contact is preserved.
    public static func incoming(
        _ clip: AudioRef, leadMs: Double, contact: Double?, fileDuration: Double, cutSample: Int
    ) throws -> (clip: AudioRef, placement: Placement) {
        let rate = Stereo.rate
        guard leadMs.isFinite, (0...60000).contains(leadMs) else {
            throw ModelError.invalid("leadMs must be 0…60000 milliseconds.")
        }
        guard fileDuration.isFinite, fileDuration > 0 else { throw ModelError.invalid("Source audio is unreadable.") }
        let speed = clip.rate ?? 1
        let trim = max(0, clip.trim ?? 0)
        let leadSamples = Int((leadMs / 1000 * rate).rounded())
        let target = cutSample - leadSamples
        var out = clip
        var contactTime: Double?
        var preRoll: Double?
        if let contact {
            guard clip.reverse != true else {
                throw ModelError.invalid(
                    "Contact alignment needs a forward take; reverse is unavailable without remeasuring.")
            }
            guard contact.isFinite, contact >= 0 else {
                throw ModelError.invalid("contact must be seconds >= 0 in the original recording.")
            }
            guard contact / speed <= fileDuration + 0.000001 else {
                throw ModelError.invalid("The contact falls outside the source take.")
            }
            let roll = contact / speed - trim
            guard roll >= 0 else {
                throw ModelError.invalid("trim cuts past the contact; the aligned pre-roll handle is unavailable.")
            }
            let startSample = target - Int((roll * rate).rounded())
            out.offset = Double(startSample) / rate
            contactTime = Double(target) / rate
            preRoll = roll
        } else {
            out.offset = Double(target) / rate
        }
        let offset = out.offset ?? 0
        let start = Int((offset * rate).rounded())
        let available = max(0, fileDuration - trim)
        let play = min(available, out.length ?? available)
        let end = offset + play
        let anchor = max(0, contactTime ?? offset)
        let placement = Placement(
            id: clip.id ?? "", isIncoming: true, offset: offset, offsetSample: start, length: out.length,
            end: end, endSample: Int((end * rate).rounded()), contact: contactTime, preRoll: preRoll,
            lead: max(0, Double(cutSample) / rate - anchor), tail: nil, truncation: nil, shortfall: nil,
            skipped: max(0, -offset))
        return (out, placement)
    }

    /// L-cut: lets an outgoing clip end at `carryMs` after the cut including its release. The
    /// clip's `length` is set so its audible end lands there; a shorter take reports shortfall.
    public static func outgoing(
        _ clip: AudioRef, carryMs: Double, fileDuration: Double, cutSample: Int
    ) throws -> (clip: AudioRef, placement: Placement) {
        let rate = Stereo.rate
        guard carryMs.isFinite, (0...60000).contains(carryMs) else {
            throw ModelError.invalid("carryMs must be 0…60000 milliseconds.")
        }
        guard fileDuration.isFinite, fileDuration > 0 else { throw ModelError.invalid("Source audio is unreadable.") }
        let trim = max(0, clip.trim ?? 0)
        let cutTime = Double(cutSample) / rate
        let endSample = cutSample + Int((carryMs / 1000 * rate).rounded())
        let endTime = Double(endSample) / rate
        let start = clip.offset ?? 0
        let desired = endTime - start
        guard desired > 1 / rate else {
            throw ModelError.invalid("The outgoing clip starts at or after the requested L-cut end.")
        }
        let available = max(0, fileDuration - trim)
        var out = clip
        out.length = desired
        let actualEnd = start + min(available, desired)
        let placement = Placement(
            id: clip.id ?? "", isIncoming: false, offset: start, offsetSample: Int((start * rate).rounded()),
            length: desired, end: actualEnd, endSample: Int((actualEnd * rate).rounded()), contact: nil, preRoll: nil,
            lead: nil, tail: max(0, actualEnd - cutTime), truncation: max(0, available - desired),
            shortfall: max(0, desired - available), skipped: max(0, -start))
        return (out, placement)
    }

    /// Replaces clips by ID in place, appends new IDs and preserves every unrelated track.
    public static func upsert(_ tracks: [AudioRef], _ clips: [AudioRef]) -> [AudioRef] {
        var result = tracks
        for clip in clips {
            guard let id = clip.id, !id.isEmpty else { continue }
            if let index = result.firstIndex(where: { $0.id == id }) {
                result[index] = clip
                var j = result.count - 1
                while j > index {
                    if result[j].id == id { result.remove(at: j) }
                    j -= 1
                }
            } else {
                result.append(clip)
            }
        }
        return result
    }
}
