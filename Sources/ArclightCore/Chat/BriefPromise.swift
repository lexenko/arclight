import Foundation

public struct BriefPromise: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case music
        case silence
        case soundDesign
        case lighting
        case noCaptions
        case spatial3D
        case designReference
        case duration
        case world
        case custom
    }

    public var kind: Kind
    public var ask: String
    public var required: Bool
    public var source: String

    public init(kind: Kind, ask: String, required: Bool = true, source: String = "brief") {
        self.kind = kind
        self.ask = ask
        self.required = required
        self.source = source
    }
}

public struct BriefAnalysis: Codable, Equatable, Sendable {
    public var register: GenreRegister
    public var promises: [BriefPromise]
    public var explicitSilence: Bool
    public var expectsMusic: Bool
    public var negativeResolutions: [NegationResolution]

    public init(
        register: GenreRegister, promises: [BriefPromise], explicitSilence: Bool, expectsMusic: Bool,
        negativeResolutions: [NegationResolution] = []
    ) {
        self.register = register
        self.promises = promises
        self.explicitSilence = explicitSilence
        self.expectsMusic = expectsMusic
        self.negativeResolutions = negativeResolutions
    }

    public var summaryText: String {
        var lines = ["Register: \(register.label)"]
        lines.append(
            "Music expectation: \(explicitSilence ? "no music (preserve any requested sound design)" : (expectsMusic ? "score expected" : "optional/restraint"))"
        )
        if !promises.isEmpty {
            lines.append("Explicit promises:")
            for promise in promises {
                lines.append("- [\(promise.kind.rawValue)] \(promise.ask) (\(promise.source))")
            }
        }
        if !negativeResolutions.isEmpty {
            lines.append("State-aware feedback resolutions:")
            for resolution in negativeResolutions {
                lines.append("- \"\(resolution.phrase)\" -> \(resolution.meaning.rawValue): \(resolution.explanation)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension BriefPromise {
    public static func extract(
        from transcript: ChatTranscript, currentAudio: AudioSceneState? = nil
    ) -> BriefAnalysis {
        let request = DirectorRequest(transcript: transcript)
        return extract(
            userTurns: request.userTurns, pickedWorlds: request.pickedWorlds, currentAudio: currentAudio,
            resolutionsByTurn: request.resolutionsByTurn)
    }

    public static func extract(
        userTurns: [String], pickedWorlds: [ChatChoice.Option] = [], currentAudio: AudioSceneState? = nil,
        resolutionsByTurn: [Int: NegationResolution] = [:], musicPreference: AudioDirection.Music? = nil
    ) -> BriefAnalysis {
        let worldText = pickedWorlds.map { option in
            let tags = (option.tags ?? []).joined(separator: " ")
            return [option.title, tags, option.note ?? ""].joined(separator: " ")
        }.joined(separator: "\n")
        let combined = (userTurns + [worldText]).joined(separator: "\n")
        let register = classifyRegister(combined)

        var builder = Builder()
        // A project preference overrides the register. Later feedback can override both.
        if musicPreference == .effects {
            builder.add(
                .silence, "Effects only. Keep music out and preserve environmental sound.", source: "sound direction")
        } else if musicPreference == .score {
            builder.add(.music, "Include a fitting score", source: "sound direction")
        }
        let audio = currentAudio ?? AudioSceneState()
        for (index, raw) in userTurns.enumerated() {
            let turn = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !turn.isEmpty else { continue }
            let resolution =
                resolutionsByTurn[index] ?? resolveNegation(turn, against: audio, isInitialBrief: index == 0)
            builder.read(
                turn.lowercased(), source: index == 0 ? "initial brief" : "user feedback #\(index)",
                resolution: resolution)
        }
        return builder.finish(register: register, worlds: pickedWorlds, musicPreference: musicPreference)
    }

    private struct Builder {
        var promises: [BriefPromise] = []
        var resolutions: [NegationResolution] = []

        /// Keep the first source of a repeated request and replace conflicting audio instructions.
        mutating func add(_ kind: Kind, _ ask: String, source: String) {
            if kind == .music { promises.removeAll { $0.kind == .silence } }
            if kind == .silence { promises.removeAll { $0.kind == .music } }
            guard !promises.contains(where: { $0.kind == kind && $0.ask == ask }) else { return }
            promises.append(BriefPromise(kind: kind, ask: ask, source: source))
        }

        mutating func read(_ text: String, source: String, resolution: NegationResolution?) {
            if let resolution {
                resolutions.append(resolution)
                switch resolution.meaning {
                case .missing:
                    add(.music, "Add fitting music/score (\(resolution.explanation))", source: source)
                case .remove, .explicitSilence:
                    add(.silence, "Keep music out / honor explicit silence (\(resolution.phrase))", source: source)
                }
            } else if matchesPositiveMusicRequest(text) {
                add(.music, "Include fitting music/score", source: source)
            }
            for (kind, ask, cues) in requests where cues.contains(where: { containsWordPhrase(text, $0) }) {
                add(kind, ask, source: source)
            }
            if text.contains("https://") || text.contains("http://") || text.contains("landing page") {
                add(
                    .designReference, "Inherit the referenced product/landing page design system and facts",
                    source: source)
            }
            if let duration = extractDuration(text) {
                add(.duration, "Respect requested duration around \(duration)s", source: source)
            }
        }

        mutating func finish(
            register: GenreRegister, worlds: [ChatChoice.Option], musicPreference: AudioDirection.Music?
        ) -> BriefAnalysis {
            for world in worlds {
                add(.world, world.reviewSummary("Honor chosen world \"\(world.title)\""), source: "world choice")
            }
            let silence = promises.contains { $0.kind == .silence }
            let hasMusic = promises.contains { $0.kind == .music }
            let hasMotif = worlds.contains { world in
                guard let sound = world.sound else { return false }
                return sound.clip.role == nil || sound.clip.role == "music"
            }
            // With Pulse the action itself can carry the rhythm. A subsequent
            // request for music or a chosen musical idea still takes priority.
            let expectsMusic =
                !silence && (hasMusic || hasMotif || (musicPreference == nil && register.defaultsToScore))
            if expectsMusic && !hasMusic {
                add(
                    .music, "Open \(register.label) brief expects a fitting music score unless silence is explicit",
                    source: "register:\(register.rawValue)")
            }
            return BriefAnalysis(
                register: register, promises: promises, explicitSilence: silence,
                expectsMusic: expectsMusic, negativeResolutions: resolutions)
        }
    }

    private static let requests: [(Kind, String, [String])] = [
        (
            .soundDesign, "Strong sound design and atmospheric audio",
            ["sound design", "foley", "soundscape", "sound-central", "audio design"]
        ),
        (
            .lighting, "Motivated cinematic lighting and atmospheric depth",
            ["lighting", "chiaroscuro", "dramatic light", "atmospheric", "cinematic"]
        ),
        (
            .noCaptions, "Show visually and sonically without relying on explanatory captions",
            [
                "no captions", "without captions", "no text", "without text", "never say", "show don't tell",
                "show, don't tell", "just says the text", "don't just say",
            ]
        ),
        (
            .spatial3D, "Stage in real 3D space with genuine depth",
            ["real 3d", "3d space", "in 3d", "camera move", "real space"]
        ),
    ]

    private static func matchesPositiveMusicRequest(_ lower: String) -> Bool {
        // An instrument can be the object on screen. A visual motif or a
        // narrative beat alone does not promise the listener a separate score.
        let cues = [
            "music", "score", "soundtrack", "melody", "song", "musical", "accompaniment", "bassline",
            "add a beat", "play a beat", "write a beat", "backing track",
        ]
        if cues.contains(where: { containsWordPhrase(lower, $0) }) { return true }
        let words = lower.split { !$0.isLetter }.map(String.init)
        for index in words.indices {
            let before = words[..<index].suffix(3)
            if before.contains("no") || before.contains("without") || before.contains("not")
                || before.contains("don") || before.contains("avoid")
            {
                continue
            }
            let next = words.dropFirst(index + 1).first ?? ""
            let performance = ["solo", "riff", "chords", "part", "arpeggio"].contains(next)
            guard performance || before.contains("play") || before.contains("hear") || before.contains("compose")
            else { continue }
            let name = words[index]
            // Several short voice IDs also name a material or a character's role.
            if !performance && ["steel", "nylon", "lead", "felt", "keys", "pulse"].contains(name) { continue }
            if SoundPhrase.pitchedVoiceNames.contains(name) || ["saxophone", "synth", "orchestra"].contains(name) {
                return true
            }
        }
        return false
    }

    static func containsWordPhrase(_ text: String, _ phrase: String) -> Bool {
        if phrase.contains("://") { return text.contains(phrase) }
        var searchStart = text.startIndex
        while let range = text.range(of: phrase, range: searchStart..<text.endIndex) {
            let beforeOK =
                range.lowerBound == text.startIndex
                || !text[text.index(before: range.lowerBound)].isLetter
                    && !text[text.index(before: range.lowerBound)].isNumber
            let afterOK =
                range.upperBound == text.endIndex
                || !text[range.upperBound].isLetter && !text[range.upperBound].isNumber
            if beforeOK && afterOK { return true }
            searchStart = range.upperBound
        }
        return false
    }

    private static func extractDuration(_ lower: String) -> String? {
        let pattern = #/\b(\d+(?:\.\d+)?)\s*(?:s|sec|secs|second|seconds)\b/#
        guard let match = lower.firstMatch(of: pattern) else { return nil }
        return String(match.1)
    }
}
