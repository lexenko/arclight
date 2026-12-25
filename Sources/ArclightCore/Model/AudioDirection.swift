import Foundation

public struct AudioDirection: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable { case spots, soundscape }
    public enum Music: String, Codable, Sendable, CaseIterable { case effects, pulse, score }
    public enum Character: String, Codable, Sendable, CaseIterable { case natural, tactile, stylized }
    public enum Space: String, Codable, Sendable, CaseIterable { case close, room, wide }
    public enum Perspective: String, Codable, Sendable, CaseIterable {
        case subject, observer, shift

        public var guidance: String {
            switch self {
            case .subject: "Hear what the main character notices, even in a wide shot."
            case .observer: "Hear the scene as a bystander in the space would."
            case .shift: "Move between the two perspectives when the story turns."
            }
        }
    }
    public var perspective: Perspective?
    public var music: Music?
    public var character: Character?
    public var space: Space?
    public var intensity: SoundIntensity?

    public init() {}

    public var mode: Mode?
    public var externalMusic: Bool?
    public var externalVoice: Bool?
    public var notes: String?
}

extension AudioRef {
    func checkingEffects() throws -> Self {
        if let role, !["voice", "music", "ambience", "sfx"].contains(role) {
            throw ModelError.invalid("Unknown soundtrack role")
        }
        if let width, !(0...2).contains(width) { throw ModelError.invalid("Stereo width must be 0…2") }
        if let send, !send.isFinite || !(0...1).contains(send) {
            throw ModelError.invalid("Room send must be 0…1")
        }
        if let loopFade, !loopFade.isFinite || !(0...5).contains(loopFade) {
            throw ModelError.invalid("Loop fade must be 0…5 seconds")
        }
        if let eq, eq.count != 3 || !eq.allSatisfy({ (-18...18).contains($0) }) {
            throw ModelError.invalid("EQ expects three gains in −18…18 dB")
        }
        if let automation {
            guard automation.count <= 1024 else { throw ModelError.invalid("Too many audio keyframes") }
            var last = -1.0
            for point in automation {
                guard point.count == 2, (0...86400).contains(point[0]), point[0] > last, (0...4).contains(point[1])
                else { throw ModelError.invalid("Use increasing [seconds, gain 0…4] pairs") }
                last = point[0]
            }
        }
        return self
    }
}

extension Project {
    public func validateSoundtrack() throws {
        if let soundTail, !(0...10).contains(soundTail) { throw ModelError.invalid("soundTail must be 0…10 seconds") }
        if let notes = audioDirection?.notes, notes.count > 1200 {
            throw ModelError.invalid("Limit audio notes to 1200 characters")
        }
        guard let soundtrack else { return }
        guard soundtrack.count <= 128 else { throw ModelError.invalid("Too many project audio clips") }
        for track in soundtrack {
            guard track.role != nil, !track.src.isEmpty, !track.src.contains("/"), !track.src.hasPrefix("."),
                [track.trim, track.fadeIn, track.fadeOut, track.length].compactMap({ $0 }).allSatisfy({
                    (0...86400).contains($0)
                }),
                abs(track.offset ?? 0) <= 86400
            else { throw ModelError.invalid("Invalid project audio source, role or timing") }
            _ = try SceneOps.mergeSound(track, [:])
        }
    }
}
