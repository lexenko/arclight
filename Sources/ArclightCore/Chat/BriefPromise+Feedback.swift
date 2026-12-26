import Foundation

public struct AudioSceneState: Equatable, Sendable {
    public var roles: Set<String>
    public var clipCount: Int

    public var hasMusic: Bool { roles.contains("music") || roles.contains("score") }
    public var hasVoice: Bool { roles.contains("voice") || roles.contains("narration") || roles.contains("dialogue") }
    public var hasAmbience: Bool { roles.contains("ambience") }
    public var hasSFX: Bool { roles.contains("sfx") || roles.contains("foley") }

    public init(roles: Set<String> = [], clipCount: Int = 0) {
        self.roles = Set(roles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        self.clipCount = max(clipCount, self.roles.count)
    }

    public init(scene: Scene, project: Project? = nil) {
        var clips = scene.resolvedAudibleClips().filter {
            $0.stemGain > 0 && ($0.ref.gain ?? 1) > 0 && ($0.ref.offset ?? 0) < scene.duration
        }.map(\.ref)
        if let soundtrack = project?.soundtrack {
            clips += soundtrack.filter { $0.mute != true && !$0.src.isEmpty && ($0.gain ?? 1) > 0 }
        }
        var collected = Set<String>()
        for clip in clips {
            let explicit = clip.role?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let explicit, !explicit.isEmpty {
                collected.insert(explicit)
            } else if clip == scene.audio {
                collected.insert("voice")
            } else {
                collected.insert("sfx")
            }
        }
        self.roles = collected
        self.clipCount = clips.count
    }
}

public enum NegationMeaning: String, Codable, Equatable, Sendable {
    case missing
    case remove
    case explicitSilence
}

public struct NegationResolution: Codable, Equatable, Sendable {
    public var target: String
    public var phrase: String
    public var meaning: NegationMeaning
    public var explanation: String

    public init(target: String, phrase: String, meaning: NegationMeaning, explanation: String) {
        self.target = target
        self.phrase = phrase
        self.meaning = meaning
        self.explanation = explanation
    }
}

extension BriefPromise {
    public static func resolveNegation(
        _ feedback: String, against state: AudioSceneState, isInitialBrief: Bool = false
    ) -> NegationResolution? {
        let trimmed = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // Explicit removal commands always mean remove/keep out.
        let removePhrases = [
            "remove the music", "remove music", "drop the music", "drop music", "mute the music", "mute music",
            "turn off the music", "turn off music", "cut the music", "cut music", "strip the music",
            "take out the music", "keep the score out", "keep music out", "leave out music", "leave the music out",
        ]
        if let hit = removePhrases.first(where: { lower.contains($0) }) {
            return NegationResolution(
                target: "music", phrase: hit, meaning: .remove,
                explanation: "Explicit request to remove or exclude music.")
        }

        // Unambiguous explicit silence directives always mean intentional silence.
        let silencePhrases = [
            "silence only", "pure silence", "complete silence", "explicit silence", "intentional silence",
            "keep it scoreless", "stay scoreless", "scoreless", "no music please", "without any music",
            "no soundtrack please", "silent cut", "silent film", "silent opening", "hush only",
            "ambience only", "foley only", "no score please", "ambient sound only", "diegetic sound only",
            "only environmental sound", "only natural sound", "sound effects only", "just the room tone",
        ]
        if let hit = silencePhrases.first(where: { lower.contains($0) }) {
            return NegationResolution(
                target: "music", phrase: hit, meaning: .explicitSilence,
                explanation: "User explicitly requested silence or a scoreless cut.")
        }

        // Explicit "missing music" complaint.
        let missingPhrases = ["missing music", "lacks music", "needs music", "where is the music", "still no music"]
        if let hit = missingPhrases.first(where: { lower.contains($0) }) {
            return NegationResolution(
                target: "music", phrase: hit, meaning: .missing,
                explanation: "User explicitly reported that music is missing.")
        }

        // Bare negative phrases ("No music", "2. No music", "No score", "No soundtrack", "Without music").
        let musicNegations = [
            "there's no music", "there is no music", "no music", "no score", "no soundtrack", "zero music",
            "without music",
        ]
        let soundNegations = ["there's no sound", "there is no sound", "no sound", "no audio"]
        if let hit = musicNegations.first(where: { containsWordPhrase(lower, $0) }) {
            return resolveBareNegation(hit, music: true, initial: isInitialBrief, present: state.hasMusic)
        }
        if let hit = soundNegations.first(where: { containsWordPhrase(lower, $0) }) {
            return resolveBareNegation(hit, music: false, initial: isInitialBrief, present: state.clipCount > 0)
        }
        return nil
    }

    private static func resolveBareNegation(
        _ phrase: String, music: Bool, initial: Bool, present: Bool
    ) -> NegationResolution {
        let target = music ? "music" : "sound"
        let meaning: NegationMeaning
        let explanation: String
        if initial {
            meaning = .explicitSilence
            explanation = "Initial brief explicitly specified no \(target)."
        } else if present {
            meaning = .remove
            explanation =
                music
                ? "Current cut already has a music stem, so \"\(phrase)\" means remove or keep music out."
                : "Current cut has audio clips, so \"\(phrase)\" means remove audio."
        } else {
            meaning = .missing
            explanation =
                music
                ? "Current cut is scoreless (no music stem), so \"\(phrase)\" reports missing music."
                : "Current cut has no audible clips, so \"\(phrase)\" reports missing sound."
        }
        return NegationResolution(target: target, phrase: phrase, meaning: meaning, explanation: explanation)
    }
}
