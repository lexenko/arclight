import Foundation
import Testing

@testable import ArclightCore

@Suite(.serialized) struct DirectorReviewTests {
    @Test func musicDirectionOverridesGenreAndYieldsToTheCurrentRequest() {
        let essay = "Create a philosophical essay opening."
        let pulse = BriefPromise.extract(userTurns: [essay], musicPreference: .pulse)
        #expect(!pulse.expectsMusic && !pulse.explicitSilence)
        let scored = BriefPromise.extract(userTurns: [essay, "Add a score"], musicPreference: .pulse)
        #expect(scored.expectsMusic && !scored.explicitSilence)
        let ambient = BriefPromise.extract(userTurns: [essay], musicPreference: .effects)
        #expect(!ambient.expectsMusic && ambient.explicitSilence)
        #expect(!ambient.promises.contains { $0.kind == .music })
        let revised = BriefPromise.extract(userTurns: [essay, "Add music"], musicPreference: .effects)
        #expect(revised.expectsMusic && !revised.explicitSilence)
        #expect(!revised.promises.contains { $0.kind == .silence })
        let chart = BriefPromise.extract(userTurns: ["Animate a bar chart"], musicPreference: .score)
        #expect(chart.expectsMusic)
        let quiet = BriefPromise.extract(userTurns: ["Keep it scoreless"], musicPreference: .score)
        #expect(quiet.explicitSilence && !quiet.expectsMusic)
    }

    @Test func aPlayerOnScreenIsDifferentFromAnAudibleRequest() {
        for name in ["piano", "cello", "guitar", "saxophone", "harmonica", "synth", "kalimba"] {
            let subject = BriefPromise.extract(
                userTurns: ["Show a \(name) in the opening shot."], musicPreference: .effects)
            #expect(!subject.expectsMusic && subject.explicitSilence)
            let performance = BriefPromise.extract(userTurns: ["Play a \(name) solo."], musicPreference: .effects)
            #expect(performance.expectsMusic && !performance.explicitSilence)
        }
        let shape = BriefPromise.extract(
            userTurns: ["Repeat this visual motif on the last beat."], musicPreference: .effects)
        #expect(!shape.expectsMusic && shape.explicitSilence)
        let material = BriefPromise.extract(
            userTurns: ["Let us hear the steel door close."], musicPreference: .effects)
        #expect(!material.expectsMusic && material.explicitSilence)
    }

    private func passingVerdict(
        textCarried: Bool = false,
        musicPass: Bool = true,
        registerPass: Bool = true,
        promises: [DirectorVerdict.PromiseCheck] = [],
        verdict: String = "pass",
        findings: [DirectorVerdict.Finding] = []
    ) -> DirectorVerdict {
        DirectorVerdict(
            audioEvidence: "sheet+stats",
            coldRead: .init(
                first3s: "Dimly lit room with directional key light and slow camera drift.",
                expectation: "A quiet turning point arrives as tension gathers.",
                textCarried: textCarried,
                evidence: "t=0.15s–2.65s warm tungsten key on table; audio sheet shows steady rise."),
            checks: .init(
                intent: .init(pass: true, score: 4, evidence: "t=1.15s specific world matches emotional tone."),
                worldLighting: .init(pass: true, score: 4, evidence: "t=2.15s motivated key light with clear falloff."),
                clarity: .init(pass: true, score: 4, evidence: "First 3s establish place and tension cleanly."),
                avArc: .init(pass: true, score: 4, evidence: "Audio sheet shows gather, withhold at 6s, then payoff."),
                music: .init(
                    pass: musicPass, score: musicPass ? 4 : 0,
                    evidence: musicPass ? "Music stem builds from -28 to -16 LUFS." : "No music stem present."),
                register: .init(
                    pass: registerPass, score: registerPass ? 4 : 1,
                    evidence: registerPass ? "Register matches brief." : "Register inverted relative to brief.")),
            promises: promises,
            verdict: verdict,
            findings: findings)
    }

    private func makeEvidence(
        userTurns: [String],
        audioRoles: Set<String>,
        textNodes: [DirectorReview.TextSummary] = [],
        brief: String? = nil
    ) -> DirectorReview.Evidence {
        let state = AudioSceneState(roles: audioRoles, clipCount: audioRoles.count)
        let analysis = BriefPromise.extract(userTurns: userTurns, currentAudio: state)
        return DirectorReview.Evidence(
            sceneID: "scene-1",
            revisions: ["scene-1": 1],
            fingerprint: Data([1, 2, 3]),
            frameTimes: [0.15, 0.65, 1.15, 1.65, 2.15, 2.65, 5.0, 9.8],
            openingFrameCount: 6,
            framePaths: [],
            audioSheetPath: nil,
            mixReportText: "mix: -20 LUFS",
            stems: audioRoles.sorted().map {
                .init(id: $0, src: "\($0).wav", role: $0, from: 0, to: 10, isReference: false)
            },
            textNodes: textNodes,
            audioState: state,
            analysis: analysis,
            brief: brief ?? userTurns.joined(separator: "\n"))
    }

    @Test func unbriefedReaderCannotFillInObscuredWordsFromInventory() {
        let evidence = makeEvidence(
            userTurns: ["Show a brass sundial."], audioRoles: [],
            textNodes: [.init(id: "inscription", text: "EAST MERIDIAN", start: 1, end: 4)])
        let blind = DirectorReview.coldReadPrompt(evidence: evidence)
        #expect(!blind.contains("EAST MERIDIAN"))
        #expect(!blind.contains("brass sundial"))
        let read = DirectorVerdict.ColdRead(
            first3s: "A disc.", expectation: "A shadow moves.", textCarried: false, evidence: "2s EAST [?]")
        let review = DirectorReview.inspectionPrompt(evidence: evidence, coldRead: read, previous: [])
        #expect(review.contains("EAST MERIDIAN"))
        #expect(review.contains("2s EAST [?]"))
    }

    @Test func environmentalDirectionOverridesDefaultScoreUntilMusicIsRequested() {
        for words in ["ambient sound only", "diegetic sound only", "sound effects only"] {
            let brief = "Make a short cinematic story with " + words
            let quiet = makeEvidence(userTurns: [brief], audioRoles: ["ambience"])
            #expect(!quiet.analysis.expectsMusic)
            let turn = makeEvidence(userTurns: [brief, "Add music"], audioRoles: ["ambience"])
            #expect(turn.analysis.expectsMusic)
        }
    }

    @Test func musicPromiseFailsOnScorelessSceneAndExplicitSilencePasses() throws {
        // Open dramatic essay brief without music -> hard fail even if reviewer says "pass".
        let scorelessEssay = makeEvidence(
            userTurns: ["Create an atmospheric opening for a philosophical essay about wanting more."],
            audioRoles: ["sfx", "ambience"])
        #expect(scorelessEssay.analysis.register == .essay)
        #expect(scorelessEssay.analysis.expectsMusic)
        #expect(!scorelessEssay.analysis.explicitSilence)

        let overlyGenerous = passingVerdict(musicPass: true, verdict: "pass")
        let failed = try DirectorReview.validate(overlyGenerous, evidence: scorelessEssay)
        #expect(!failed.passed)
        #expect(failed.verdict.verdict == "revise")
        #expect(failed.findings.contains { $0.problem.lowercased().contains("scoreless") })

        // Scored essay scene passes cleanly.
        let scoredEssay = makeEvidence(
            userTurns: ["Create an atmospheric opening for a philosophical essay about wanting more."],
            audioRoles: ["music", "ambience"])
        let passed = try DirectorReview.validate(passingVerdict(), evidence: scoredEssay)
        #expect(passed.passed)
        #expect(passed.verdict.verdict == "pass")

        // Explicit silence brief on a scoreless scene passes without forcing music.
        let explicitSilence = makeEvidence(
            userTurns: ["Create a philosophical essay opening. Keep it scoreless, silence only."],
            audioRoles: ["ambience"])
        #expect(explicitSilence.analysis.explicitSilence)
        #expect(!explicitSilence.analysis.expectsMusic)
        let silencePassed = try DirectorReview.validate(
            passingVerdict(
                musicPass: false, verdict: "revise",
                findings: [
                    .init(priority: 1, at: 0, problem: "No music", fix: "Add score")
                ]),
            evidence: explicitSilence)
        #expect(silencePassed.passed)
        #expect(silencePassed.verdict.verdict == "pass")
    }

    @Test func captionCrutchFlagsThesisTextButNotChartLabels() throws {
        // Narrative essay where thesis captions carry the turning point -> hard fail.
        let essayWithCaptions = makeEvidence(
            userTurns: ["Philosophical essay opening about desire and doubt."],
            audioRoles: ["music"],
            textNodes: [
                .init(id: "thesis", text: "She wants more. Does she like it?", start: 2.0, end: 6.0)
            ])
        let essayVerdict = try DirectorReview.validate(
            passingVerdict(textCarried: true, verdict: "pass"), evidence: essayWithCaptions)
        #expect(!essayVerdict.passed)
        #expect(essayVerdict.verdict.verdict == "revise")
        #expect(essayVerdict.findings.contains { $0.problem.lowercased().contains("caption crutch") })

        // Clean data chart with value labels -> NOT a caption crutch!
        let chartWithLabels = makeEvidence(
            userTurns: ["Build a clean quarterly revenue bar chart comparing Q1, Q2, Q3, and Q4 metrics."],
            audioRoles: [],
            textNodes: [
                .init(id: "q1", text: "Q1 $1.2M", start: 0.5, end: 8.0),
                .init(id: "q4", text: "Q4 $3.8M", start: 2.0, end: 8.0),
            ])
        #expect(chartWithLabels.analysis.register == .dataChart)
        #expect(chartWithLabels.analysis.register.expectsFunctionalText)
        let chartVerdict = try DirectorReview.validate(
            passingVerdict(textCarried: true, verdict: "pass"), evidence: chartWithLabels)
        #expect(chartVerdict.passed)
        #expect(chartVerdict.verdict.verdict == "pass")
    }

    @Test func registerProfileRejectsTrailerDramaOnCleanChartAndCuteClayOnEssay() throws {
        #expect(BriefPromise.classifyRegister("Clean quarterly revenue bar chart Q1–Q4") == .dataChart)
        #expect(BriefPromise.classifyRegister("Product launch promo for https://arclight.dev") == .productPromo)
        #expect(BriefPromise.classifyRegister("Sell me on a pocket umbrella. 15 seconds.") == .productPromo)
        #expect(BriefPromise.classifyRegister("An ad for a folding notebook") == .productPromo)
        #expect(BriefPromise.classifyRegister("A short film about a salesman trying to sell me a clock") == .cinematic)
        #expect(BriefPromise.classifyRegister("Existential philosophical video essay about longing") == .essay)
        #expect(
            BriefPromise.classifyRegister("Visual piece on the technological singularity and entropy") == .conceptual)
        #expect(BriefPromise.classifyRegister("A dark noir short film prologue on a night train") == .cinematic)

        // Dark trailer lighting on a clean chart -> register check fails -> forced revise.
        let chart = makeEvidence(
            userTurns: ["Create a clean bar chart showing annual revenue growth."],
            audioRoles: [])
        let darkChartVerdict = try DirectorReview.validate(
            passingVerdict(registerPass: false, verdict: "pass"), evidence: chart)
        #expect(!darkChartVerdict.passed)
        #expect(darkChartVerdict.verdict.verdict == "revise")
        #expect(darkChartVerdict.findings.contains { $0.problem.lowercased().contains("register") })

        // Cute clay literalism on a serious existential essay -> register check fails -> forced revise.
        let essay = makeEvidence(
            userTurns: ["Existential philosophical essay about human desire."],
            audioRoles: ["music"])
        let clayEssayVerdict = try DirectorReview.validate(
            passingVerdict(registerPass: false, verdict: "pass"), evidence: essay)
        #expect(!clayEssayVerdict.passed)
        #expect(clayEssayVerdict.verdict.verdict == "revise")
    }

    @Test func reviseRequiresEvidenceAndActionableFindings() {
        let evidence = makeEvidence(userTurns: ["Cinematic story opening."], audioRoles: ["music"])
        var emptyEvidence = passingVerdict()
        emptyEvidence.checks.intent.evidence = "   "
        #expect(throws: DirectorReview.Failure.invalid) {
            try DirectorReview.validate(emptyEvidence, evidence: evidence)
        }
        var emptyPromiseEvidence = passingVerdict(promises: [.init(ask: "Music", status: "met", evidence: "")])
        #expect(throws: DirectorReview.Failure.invalid) {
            try DirectorReview.validate(emptyPromiseEvidence, evidence: evidence)
        }
        emptyPromiseEvidence = passingVerdict(verdict: "revise", findings: [])
        #expect(throws: DirectorReview.Failure.invalid) {
            try DirectorReview.validate(emptyPromiseEvidence, evidence: evidence)
        }
    }

    @Test func silenceDoesNotSuppressOtherFailuresOrPermitUnsupportedRevisions() throws {
        let evidence = makeEvidence(userTurns: ["No music"], audioRoles: [])
        var verdict = passingVerdict(musicPass: false, verdict: "revise")
        #expect(throws: DirectorReview.Failure.invalid) {
            try DirectorReview.validate(verdict, evidence: evidence)
        }
        verdict.checks.clarity.pass = false
        let review = try DirectorReview.validate(verdict, evidence: evidence)
        #expect(!review.passed)
        #expect(review.hardReasons == ["clarity check failed: \(verdict.checks.clarity.evidence)"])
        #expect(review.findings.count == 1)
    }

    @Test func everySchemaCheckRequiresEvidenceAndCanForceRevision() throws {
        let evidence = makeEvidence(userTurns: ["A short film"], audioRoles: ["music"])
        let verdict = passingVerdict()
        let fields = try #require(DirectorReview.verdictSchema["properties"]?["checks"]?["required"]?.array)
        let encoded = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(verdict))
        var object = try #require(encoded.object)
        var checks = try #require(encoded["checks"]?.object)
        #expect(fields.compactMap(\.string) == ["intent", "worldLighting", "clarity", "avArc", "music", "register"])
        #expect(Set(fields.compactMap(\.string)) == Set(checks.keys))
        for key in checks.keys.sorted() {
            let original = checks[key]
            checks[key] = ["pass": false, "score": 1, "evidence": "Issue"]
            object["checks"] = .object(checks)
            let raw = try JSONEncoder().encode(object)
            let review = try DirectorReview.evaluate(String(decoding: raw, as: UTF8.self), evidence: evidence)
            #expect(!review.passed && review.hardReasons.count == 1)
            checks[key] = ["pass": true, "score": 4, "evidence": "  "]
            object["checks"] = .object(checks)
            let empty = try JSONEncoder().encode(object)
            #expect(throws: DirectorReview.Failure.invalid) {
                try DirectorReview.evaluate(String(decoding: empty, as: UTF8.self), evidence: evidence)
            }
            checks[key] = original
        }
    }

    @Test func readingRequiresTheSameFieldsOnBothPasses() throws {
        let evidence = makeEvidence(userTurns: ["A chart"], audioRoles: [])
        var verdict = passingVerdict()
        verdict.coldRead.expectation = "  \n"
        let raw = try JSONEncoder().encode(verdict.coldRead)
        #expect(throws: DirectorReview.Failure.invalid) {
            try DirectorReview.parseColdRead(String(decoding: raw, as: UTF8.self))
        }
        #expect(throws: DirectorReview.Failure.invalid) { try DirectorReview.validate(verdict, evidence: evidence) }
    }
}
