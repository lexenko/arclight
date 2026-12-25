import Foundation

public enum GenreRegister: String, Codable, CaseIterable, Sendable {
    case essay
    case cinematic
    case conceptual
    case dataChart
    case productPromo

    public var label: String {
        switch self {
        case .essay: return "essay"
        case .cinematic: return "cinematic story"
        case .conceptual: return "conceptual"
        case .dataChart: return "data/chart"
        case .productPromo: return "product promo"
        }
    }

    /// Essay, cinematic and conceptual open briefs expect a composed or matched score unless silence is explicit.
    public var defaultsToScore: Bool {
        switch self {
        case .essay, .cinematic, .conceptual: return true
        case .dataChart, .productPromo: return false
        }
    }

    /// Data charts and product promos rely on functional text (values, axis labels, CTA) rather than narrative captions.
    public var expectsFunctionalText: Bool {
        switch self {
        case .dataChart, .productPromo: return true
        case .essay, .cinematic, .conceptual: return false
        }
    }

    public var audioPolicy: String {
        switch self {
        case .essay, .cinematic, .conceptual:
            return
                "Open dramatic brief: expects a composed or matched music score that fits the action unless the maker asks for silence or only environmental sound."
        case .dataChart:
            return
                "Data/chart register: restraint is the score. Clean pulse/click/tonal bed or crisp silence is valid; never demand dark orchestral drama."
        case .productPromo:
            return
                "Product promo register: match the product's design and energy; rhythmic/motif identity is expected when energy or polish is asked; never force dark trailer drama."
        }
    }
}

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

        var promises: [BriefPromise] = []
        var resolutions: [NegationResolution] = []
        var explicitSilence = false
        var explicitMusicAsked = false

        func add(_ promise: BriefPromise) {
            if !promises.contains(where: { $0.kind == promise.kind && $0.ask == promise.ask }) {
                promises.append(promise)
            }
        }

        // Project choices take precedence over genre defaults. Explicit instructions below can override them.
        if musicPreference == .effects {
            explicitSilence = true
            add(
                BriefPromise(
                    kind: .silence, ask: "Effects only. Keep music out and preserve environmental sound.",
                    required: true, source: "sound direction"))
        } else if musicPreference == .score {
            explicitMusicAsked = true
            add(BriefPromise(kind: .music, ask: "Include a fitting score", required: true, source: "sound direction"))
        }

        for (index, rawTurn) in userTurns.enumerated() {
            let trimmed = rawTurn.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            let source = index == 0 ? "initial brief" : "user feedback #\(index)"

            // 1. Check silence / negative audio feedback first.
            if let resolution = resolutionsByTurn[index]
                ?? resolveNegation(
                    trimmed, against: currentAudio ?? AudioSceneState(), isInitialBrief: index == 0)
            {
                resolutions.append(resolution)
                switch resolution.meaning {
                case .missing:
                    explicitSilence = false
                    explicitMusicAsked = true
                    promises.removeAll { $0.kind == .silence }
                    add(
                        BriefPromise(
                            kind: .music,
                            ask: "Add fitting music/score (\(resolution.explanation))",
                            required: true, source: source))
                case .remove, .explicitSilence:
                    explicitSilence = true
                    explicitMusicAsked = false
                    promises.removeAll { $0.kind == .music }
                    add(
                        BriefPromise(
                            kind: .silence,
                            ask: "Keep music out / honor explicit silence (\(resolution.phrase))",
                            required: true, source: source))
                }
            } else if matchesPositiveMusicRequest(lower) {
                explicitSilence = false
                explicitMusicAsked = true
                promises.removeAll { $0.kind == .silence }
                add(
                    BriefPromise(
                        kind: .music,
                        ask: "Include fitting music/score",
                        required: true, source: source))
            }

            // 2. Sound design / atmosphere.
            if matchesAny(lower, ["sound design", "foley", "soundscape", "sound-central", "audio design"]) {
                add(
                    BriefPromise(
                        kind: .soundDesign,
                        ask: "Strong sound design and atmospheric audio",
                        required: true, source: source))
            }

            // 3. Lighting / atmosphere.
            if matchesAny(lower, ["lighting", "chiaroscuro", "dramatic light", "atmospheric", "cinematic"]) {
                add(
                    BriefPromise(
                        kind: .lighting,
                        ask: "Motivated cinematic lighting and atmospheric depth",
                        required: true, source: source))
            }

            // 4. Show-don't-tell / no captions.
            if matchesAny(
                lower,
                [
                    "no captions", "without captions", "no text", "without text", "never say", "show don't tell",
                    "show, don't tell", "just says the text", "don't just say",
                ])
            {
                add(
                    BriefPromise(
                        kind: .noCaptions,
                        ask: "Show visually and sonically without relying on explanatory captions",
                        required: true, source: source))
            }

            // 5. 3D / real space.
            if matchesAny(lower, ["real 3d", "3d space", "in 3d", "camera move", "real space"]) {
                add(
                    BriefPromise(
                        kind: .spatial3D,
                        ask: "Stage in real 3D space with genuine depth",
                        required: true, source: source))
            }

            // 6. Reference URL / brand design.
            if lower.contains("https://") || lower.contains("http://") || lower.contains("landing page") {
                add(
                    BriefPromise(
                        kind: .designReference,
                        ask: "Inherit the referenced product/landing page design system and facts",
                        required: true, source: source))
            }

            // 7. Explicit duration target (e.g., "15s", "12 seconds").
            if let duration = extractDuration(lower) {
                add(
                    BriefPromise(
                        kind: .duration,
                        ask: "Respect requested duration around \(duration)s",
                        required: true, source: source))
            }
        }

        // 8. Picked world commitments & teaser refs.
        for world in pickedWorlds {
            var parts = ["Honor chosen world \"\(world.title)\""]
            if let tags = world.tags, !tags.isEmpty {
                parts.append("(\(tags.joined(separator: ", ")))")
            }
            if let note = world.note, !note.isEmpty {
                parts.append("— \(note)")
            }
            var refs: [String] = []
            if let visual = world.visual {
                let times = visual.times.map { String(format: "%g", $0) }.joined(separator: ", ")
                refs.append("scene \(visual.scene) at \(times)s")
            }
            if let sound = world.sound {
                refs.append("motif \(sound.clip.src)")
                if !explicitSilence, sound.clip.role == nil || sound.clip.role == "music" {
                    explicitMusicAsked = true
                }
            }
            if !refs.isEmpty {
                parts.append("[\(refs.joined(separator: " · "))]")
            }
            add(BriefPromise(kind: .world, ask: parts.joined(separator: " "), required: true, source: "world choice"))
        }

        let expectsMusic: Bool
        if explicitSilence {
            expectsMusic = false
            promises.removeAll { $0.kind == .music }
        } else if explicitMusicAsked || register.defaultsToScore {
            expectsMusic = true
            if !promises.contains(where: { $0.kind == .music }) {
                add(
                    BriefPromise(
                        kind: .music,
                        ask: "Open \(register.label) brief expects a fitting music score unless silence is explicit",
                        required: true, source: "register:\(register.rawValue)"))
            }
        } else {
            expectsMusic = false
        }

        return BriefAnalysis(
            register: register,
            promises: promises,
            explicitSilence: explicitSilence,
            expectsMusic: expectsMusic,
            negativeResolutions: resolutions)
    }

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
        if let hit = musicNegations.first(where: { containsWordPhrase(lower, $0) }) {
            if isInitialBrief {
                return NegationResolution(
                    target: "music", phrase: hit, meaning: .explicitSilence,
                    explanation: "Initial brief explicitly specified no music.")
            }
            if state.hasMusic {
                return NegationResolution(
                    target: "music", phrase: hit, meaning: .remove,
                    explanation: "Current cut already has a music stem, so \"\(hit)\" means remove or keep music out.")
            }
            return NegationResolution(
                target: "music", phrase: hit, meaning: .missing,
                explanation: "Current cut is scoreless (no music stem), so \"\(hit)\" reports missing music.")
        }

        // Bare negative sound/audio feedback ("No sound", "No audio").
        let soundNegations = ["there's no sound", "there is no sound", "no sound", "no audio"]
        if let hit = soundNegations.first(where: { containsWordPhrase(lower, $0) }) {
            if isInitialBrief {
                return NegationResolution(
                    target: "sound", phrase: hit, meaning: .explicitSilence,
                    explanation: "Initial brief explicitly specified no sound.")
            }
            if state.clipCount > 0 {
                return NegationResolution(
                    target: "sound", phrase: hit, meaning: .remove,
                    explanation: "Current cut has audio clips, so \"\(hit)\" means remove audio.")
            }
            return NegationResolution(
                target: "sound", phrase: hit, meaning: .missing,
                explanation: "Current cut has no audible clips, so \"\(hit)\" reports missing sound.")
        }

        return nil
    }

    public static func classifyRegister(_ text: String) -> GenreRegister {
        let lower = text.lowercased()
        var scores: [GenreRegister: Int] = [
            .dataChart: 0, .productPromo: 0, .essay: 0, .conceptual: 0, .cinematic: 0,
        ]

        let chartSignals: [(String, Int)] = [
            ("bar chart", 4), ("line chart", 4), ("pie chart", 4), ("area chart", 4), ("data viz", 4),
            ("data visualization", 4), ("infographic", 3), ("chart", 3), ("graph", 2), ("histogram", 3),
            ("dashboard", 3), ("revenue", 2), ("quarterly", 2), ("yoy", 2), ("kpi", 2), ("metrics", 2),
            ("statistics", 2), ("percentage", 1), ("ranking", 2), ("leaderboard", 2), ("spreadsheet", 2),
            ("q1", 1), ("q2", 1), ("q3", 1), ("q4", 1), ("growth rate", 2), ("axis", 2),
        ]
        let promoSignals: [(String, Int)] = [
            ("landing page", 4), ("product promo", 4), ("product launch", 4), ("launch video", 4),
            ("app promo", 4), ("feature demo", 3), ("product demo", 3), ("brand video", 3), ("commercial", 3),
            ("sell me", 2), ("advertisement", 3), ("ad for", 3),
            ("https://", 3), ("http://", 3), ("saas", 3), ("call to action", 2), ("cta", 2),
            ("sign up", 2), ("waitlist", 2), ("pricing", 2), ("startup", 2), ("promo", 3), ("walkthrough", 2),
        ]
        let essaySignals: [(String, Int)] = [
            ("video essay", 4), ("philosophical", 3), ("philosophy", 3), ("existential", 3), ("essay", 3),
            ("moral of the story", 3), ("thesis", 2), ("meditation on", 2), ("reflection on", 2),
            ("commentary", 2), ("human nature", 2), ("meaning of", 2), ("how do you know", 2), ("why do we", 2),
        ]
        let conceptualSignals: [(String, Int)] = [
            ("singularity", 4), ("thought experiment", 3), ("conceptual", 3), ("concept piece", 3),
            ("paradox", 3), ("entropy", 3), ("quantum", 3), ("consciousness", 2), ("emergence", 2),
            ("simulation", 2), ("relativity", 2), ("infinity", 2), ("algorithm", 2), ("abstract", 2),
            ("metaphor", 1),
        ]
        let cinematicSignals: [(String, Int)] = [
            ("short film", 3), ("cinematic", 2), ("prologue", 3), ("trailer", 2), ("noir", 3),
            ("thriller", 3), ("dramatic", 2), ("moody", 2), ("atmospheric", 2), ("story", 2),
            ("film", 2), ("character", 2), ("opening", 1),
        ]

        func apply(_ register: GenreRegister, _ signals: [(String, Int)]) {
            for (phrase, weight) in signals where containsWordPhrase(lower, phrase) {
                scores[register, default: 0] += weight
            }
        }
        apply(.dataChart, chartSignals)
        apply(.productPromo, promoSignals)
        apply(.essay, essaySignals)
        apply(.conceptual, conceptualSignals)
        apply(.cinematic, cinematicSignals)

        let priority: [GenreRegister] = [.dataChart, .productPromo, .essay, .conceptual, .cinematic]
        var best: GenreRegister = .cinematic
        var bestScore = 0
        for candidate in priority {
            let score = scores[candidate, default: 0]
            if score > bestScore {
                best = candidate
                bestScore = score
            }
        }
        return best
    }

    private static func matchesPositiveMusicRequest(_ lower: String) -> Bool {
        let cues = [
            "music", "score", "soundtrack", "piano", "cello", "strings", "synth", "orchestra", "melody", "motif",
            "musical", "song", "beat",
        ]
        return cues.contains { containsWordPhrase(lower, $0) }
    }

    private static func matchesAny(_ lower: String, _ phrases: [String]) -> Bool {
        phrases.contains { containsWordPhrase(lower, $0) }
    }

    private static func containsWordPhrase(_ text: String, _ phrase: String) -> Bool {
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
