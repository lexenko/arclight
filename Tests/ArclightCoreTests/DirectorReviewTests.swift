import Foundation
import ImageIO
import Testing

@testable import ArclightCore
@testable import ArclightEditor
@testable import ArclightMCP

@Suite(.serialized) struct DirectorReviewTests {
    @Test func musicDirectionOverridesGenreAndYieldsToTheCurrentRequest() {
        let essay = "Create a philosophical essay opening."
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

    private final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ChatEvent] = []
        func add(_ e: ChatEvent) { lock.withLock { list.append(e) } }
        var events: [ChatEvent] { lock.withLock { list } }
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

    @Test func briefGestureBetweenWideSamplesChangesRepairStrip() throws {
        let project = try TempProject("gesture")
        defer { project.remove() }
        var scene = Scene(id: "gesture", duration: 18.4, nodes: [])
        scene.background = .value("#111111")
        try project.store.save(scene: scene, summary: "initial", source: .editor)
        func strip() throws -> Data {
            try DirectorReview.repairStrip(sceneID: scene.id, project: project.url, at: 9.2)
        }
        let before = try strip()
        #expect(try strip() == before)
        var hand = Node(
            id: "hand", type: "shape",
            props: [
                "x": .value(320), "y": .value(240), "shape": .value("rect"), "width": .value(220),
                "height": .value(120), "fill": .value("#ffffff"),
            ])
        hand.start = 10.45
        hand.end = 10.75
        scene.nodes.append(hand)
        try project.store.save(scene: scene, summary: "withdraw", source: .editor)
        let broad = DirectorReview.sampleTimes(duration: scene.duration, fps: 30)
        #expect(!broad.contains { (10.45...10.75).contains($0) })
        #expect(try strip() != before)
    }

    @Test func evidenceIncludesDenseFirstThreeSecondsAndAudioSheetAndTextInventory() throws {
        let project = try TempProject("director-evidence")
        defer { project.remove() }
        let outDir = project.url.appendingPathComponent("evidence-out")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Write a real 4s stereo WAV into project assets/.
        let sampleCount = Int(4.0 * Stereo.rate)
        var stereo = Stereo(count: sampleCount)
        for i in 0..<sampleCount {
            let v = Float(sin(2 * .pi * 220 * Double(i) / Stereo.rate)) * 0.25
            stereo.l[i] = v
            stereo.r[i] = v
        }
        try FileManager.default.createDirectory(at: project.store.assetsURL, withIntermediateDirectories: true)
        try SceneMix.write(stereo, to: project.store.assetsURL.appendingPathComponent("motif.wav"))

        var scene = Scene(
            id: "scene-1", duration: 12,
            nodes: [
                Node(
                    id: "title", type: "text",
                    props: [
                        "text": .value("How do you know what you feel?"),
                        "x": .value(960), "y": .value(540),
                    ])
            ])
        scene.nodes[0].start = 1.0
        scene.nodes[0].end = 5.5
        for i in 0..<4 {
            var layer = Node(id: "entry-\(i)", type: "shape")
            layer.start = 7.5 + Double(i) * 0.1
            scene.nodes.append(layer)
        }
        // A green flash spans only the fourth cell centre (5.25 s) of the 12 s sheet.
        var flash = Node(
            id: "flash", type: "shape",
            props: [
                "width": .value(1920), "height": .value(1080), "x": .value(960), "y": .value(540),
                "fill": .value("#00FF00"),
            ])
        flash.start = 5
        flash.end = 5.5
        scene.nodes.append(flash)
        scene.background = .value("#121418")
        var motif = AudioRef(src: "motif.wav")
        motif.id = "score-bed"
        motif.role = "music"
        motif.offset = 0.2
        scene.sounds = [motif]
        try project.store.save(scene: scene, summary: "initial", source: .editor)

        let request = DirectorRequest(
            brief: "Philosophical essay opening with atmospheric lighting and music.",
            userTurns: ["Philosophical essay opening with atmospheric lighting and music."])
        let evidence = try DirectorReview.renderEvidence(
            sceneID: "scene-1", project: project.url, directory: outDir, request: request)

        #expect(evidence.frameTimes.count <= ContactSheet.maxFrames)
        #expect(evidence.openingFrameCount >= 4)
        #expect(evidence.frameTimes.prefix(evidence.openingFrameCount).allSatisfy { $0 <= 3.0 })
        #expect(evidence.frameTimes.last ?? 0 > 8.0)
        #expect(evidence.framePaths.count == evidence.frameTimes.count)
        for path in evidence.framePaths {
            #expect(FileManager.default.fileExists(atPath: path))
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            #expect(data.count > 100)
        }
        let strip = try #require(evidence.passageSheetPath)
        #expect(evidence.allImagePaths.contains(strip))
        #expect(!evidence.coldReadImagePaths.contains(strip))
        let later = try #require(evidence.laterFramesPath)
        #expect(FileManager.default.fileExists(atPath: later))
        #expect(evidence.coldReadImagePaths.suffix(2).first == later)
        #expect(!evidence.allImagePaths.contains(later))
        let prompt = DirectorReview.coldReadPrompt(evidence: evidence)
        #expect(prompt.contains("later frames in time order"))
        #expect(!prompt.contains(request.brief))
        #expect(evidence.mixReportText.contains("timestamped passage strip"))
        #expect(FileManager.default.fileExists(atPath: strip))
        let sheetPath = try #require(evidence.audioSheetPath)
        #expect(FileManager.default.fileExists(atPath: sheetPath))
        #expect((try Data(contentsOf: URL(fileURLWithPath: sheetPath))).count > 500)
        let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: sheetPath) as CFURL, nil))
        let sheet = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var greenCells = [Int]()
        for i in 0..<8 {
            let cell = try #require(sheet.cropping(to: CGRect(x: 112 + i * 159 + 70, y: 42, width: 12, height: 12)))
            let ctx = try #require(ImageData.context(1, 1))
            ctx.draw(cell, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let green = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)[1]
            if green > 180 { greenCells.append(i) }
        }
        #expect(greenCells == [3])
        #expect(evidence.stems.contains { $0.id == "score-bed" && $0.role == "music" })
        #expect(evidence.audioState.hasMusic)
        #expect(evidence.textNodes.count == 1)
        #expect(evidence.textNodes[0].id == "title")
        #expect(evidence.textNodes[0].text == "How do you know what you feel?")
        #expect(evidence.textNodes[0].start == 1.0)
        #expect(evidence.textNodes[0].end == 5.5)
        #expect(evidence.mixReportText.contains("LUFS"))
        #expect(evidence.analysis.register == .essay)
    }

    @Test func invalidEvidenceIsRetriedAndStaleRevisionIsRejected() async throws {
        // 1. Direct schema/validation rejects empty evidence and empty findings on revise.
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

        // 2. Stale revision validation rejects when scene rev changed on disk.
        let temp = try TempProject("director-stale")
        defer { temp.remove() }
        var scene = Scene(
            id: "scene-1", duration: 4,
            nodes: [Node(id: "bg", type: "shape", props: ["width": .value(400), "height": .value(200)])])
        try temp.store.save(scene: scene, summary: "v1", source: .editor)
        let savedRev = try temp.store.scene("scene-1").rev
        try DirectorReview.validateRevisions(["scene-1": savedRev], project: temp.url)
        scene.duration = 5
        try temp.store.save(scene: scene, summary: "v2", source: .editor)
        #expect(throws: DirectorReview.Failure.stale) {
            try DirectorReview.validateRevisions(["scene-1": savedRev], project: temp.url)
        }

        // 3. E2E Codex retry: invalid verdict on attempt 1 is retried once and succeeds on attempt 2.
        let retryProject = try TempProject("director-retry")
        defer { retryProject.remove() }
        try JSONFile.write(
            Scene(
                id: "scene-1", duration: 4,
                nodes: [Node(id: "box", type: "shape", props: ["width": .value(200), "height": .value(200)])]),
            to: retryProject.url.appendingPathComponent("built-scene.json"))
        let validColdRead =
            #"{"first3s":"Clean geometric studio frame.","expectation":"Calm progression.","textCarried":false,"evidence":"t=0.15s crisp rectangle."}"#
        let invalidVerdict =
            #"{"audioEvidence":"sheet+stats","coldRead":\#(validColdRead),"checks":{"intent":{"pass":true,"score":4,"evidence":" "},"worldLighting":{"pass":true,"score":4,"evidence":"ok"},"clarity":{"pass":true,"score":4,"evidence":"ok"},"avArc":{"pass":true,"score":4,"evidence":"ok"},"music":{"pass":true,"score":4,"evidence":"ok"},"register":{"pass":true,"score":4,"evidence":"ok"}},"promises":[],"verdict":"pass","findings":[]}"#
        let validVerdict =
            #"{"audioEvidence":"sheet+stats","coldRead":\#(validColdRead),"checks":{"intent":{"pass":true,"score":4,"evidence":"Clear chart framing"},"worldLighting":{"pass":true,"score":4,"evidence":"Crisp hierarchy"},"clarity":{"pass":true,"score":4,"evidence":"Readable immediately"},"avArc":{"pass":true,"score":4,"evidence":"Steady rhythm"},"music":{"pass":true,"score":4,"evidence":"Restraint fits chart"},"register":{"pass":true,"score":4,"evidence":"Clean chart register"}},"promises":[],"verdict":"pass","findings":[]}"#

        let mock = retryProject.url.appendingPathComponent("mock-codex")
        let trace = retryProject.url.appendingPathComponent("trace.log")
        let script = #"""
            #!/bin/sh
            set -eu
            cat >/dev/null
            trace="\#(trace.path)"
            proj="\#(retryProject.url.path)"
            case "$*" in
                *--ephemeral*)
                    if grep -q '"first3s"' response.json && ! grep -q '"checks"' response.json; then
                        echo "cold" >> "$trace"
                        printf '%s\n' '\#(validColdRead)' > result.json
                    else
                        n=$(grep -c '^verdict$' "$trace" || true)
                        echo "verdict" >> "$trace"
                        if [ "$n" -eq 0 ]; then
                            printf '%s\n' '\#(invalidVerdict)' > result.json
                        else
                            printf '%s\n' '\#(validVerdict)' > result.json
                        fi
                    fi
                    echo '{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":5}}'
                    ;;
                *)
                    echo "author" >> "$trace"
                    cp "$proj/built-scene.json" "$proj/scenes/scene-1.json"
                    python3 -c 'import json; p="'"$proj"'/project.json"; d=json.load(open(p)); d["scenes"]=["scene-1"]; json.dump(d, open(p,"w"))'
                    echo '{"type":"thread.started","thread_id":"auth-retry"}'
                    echo '{"type":"item.completed","item":{"id":"a1","type":"agent_message","text":"Built the chart."}}'
                    echo '{"type":"turn.completed","usage":{"input_tokens":50,"output_tokens":10}}'
                    ;;
            esac
            """#
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, projectPath: retryProject.url.path, serverCommand: "/unused", session: nil)
        let sink = Events()
        let req = DirectorRequest(brief: "Clean quarterly revenue bar chart Q1–Q4.")
        try await backend.send("Make a chart", attachments: [], context: nil, reviewBrief: nil, directorReview: req) {
            sink.add($0)
        }
        let calls = try String(contentsOf: trace, encoding: .utf8)
            .split(separator: "\n").map(String.init)
        #expect(calls == ["author", "cold", "verdict", "verdict"])
        #expect(
            sink.events.contains {
                if case .toolEnd(_, let ok, _, _) = $0 { return ok }; return false
            })
        #expect(
            !sink.events.contains {
                if case .reviewHeld = $0 { return true }; return false
            })

        // 4. E2E stale revision during reviewer pass -> emits honest gap notice without holding card.
        let staleScript = #"""
            #!/bin/sh
            set -eu
            cat >/dev/null
            proj="\#(retryProject.url.path)"
            case "$*" in
                *--ephemeral*)
                    python3 -c 'import json; p="'"$proj"'/scenes/scene-1.json"; d=json.load(open(p)); d["rev"]=d.get("rev",0)+9; json.dump(d, open(p,"w"))'
                    printf '%s\n' '\#(validColdRead)' > result.json
                    echo '{"type":"turn.completed","usage":{"input_tokens":10,"output_tokens":5}}'
                    ;;
                *)
                    python3 -c 'import json; p="'"$proj"'/scenes/scene-1.json"; d=json.load(open(p)); d["rev"]=d.get("rev",0)+1; json.dump(d, open(p,"w"))'
                    echo '{"type":"thread.started","thread_id":"auth-stale"}'
                    echo '{"type":"item.completed","item":{"id":"a1","type":"agent_message","text":"Updated."}}'
                    echo '{"type":"turn.completed","usage":{"input_tokens":50,"output_tokens":10}}'
                    ;;
            esac
            """#
        let staleMock = retryProject.url.appendingPathComponent("mock-stale")
        try Data(staleScript.utf8).write(to: staleMock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staleMock.path)
        let staleBackend = CodexChatBackend(
            executable: staleMock, projectPath: retryProject.url.path, serverCommand: "/unused", session: nil)
        let staleSink = Events()
        try await staleBackend.send(
            "Make a chart", attachments: [], context: nil, reviewBrief: nil, directorReview: req
        ) { staleSink.add($0) }
        #expect(
            !staleSink.events.contains {
                if case .reviewHeld = $0 { return true }; return false
            })
        #expect(
            staleSink.events.contains {
                if case .notice(let s) = $0 { return s.contains("changed during review") }
                return false
            })
    }

    @Test func maxTwoRepairsThenDeliversWithHonestGap() async throws {
        let temp = try TempProject("director-max-repairs")
        defer { temp.remove() }
        // Prepare 3 visually distinct scene versions so fingerprints change on every repair round.
        for (i, hex) in ["#101820", "#402020", "#204030"].enumerated() {
            var s = Scene(
                id: "scene-1", duration: 6,
                nodes: [Node(id: "block", type: "shape", props: ["width": .value(300), "height": .value(200)])])
            s.background = .value(.string(hex))
            s.rev = i + 1
            try JSONFile.write(s, to: temp.url.appendingPathComponent("ver-\(i).json"))
        }

        let coldRead =
            #"{"first3s":"Dark static scene with no music.","expectation":"Unclear.","textCarried":false,"evidence":"t=0.15s flat frame; silent audio sheet."}"#
        let failingVerdict =
            #"{"audioEvidence":"sheet+stats","coldRead":\#(coldRead),"checks":{"intent":{"pass":true,"score":3,"evidence":"Moody setup"},"worldLighting":{"pass":true,"score":3,"evidence":"Dim key light"},"clarity":{"pass":true,"score":3,"evidence":"Place reads"},"avArc":{"pass":false,"score":1,"evidence":"No musical build or withhold"},"music":{"pass":false,"score":0,"evidence":"No music stem in scene"},"register":{"pass":true,"score":4,"evidence":"Matches essay"}},"promises":[{"ask":"Include fitting music/score","status":"missed","evidence":"Scene has zero music stems"}],"verdict":"revise","findings":[{"priority":1,"at":0.0,"problem":"Music score is missing on an existential essay cut","fix":"Compose a sustained score with sound_phrase"}]}"#

        let mock = temp.url.appendingPathComponent("mock-codex")
        let trace = temp.url.appendingPathComponent("trace.log")
        let script = #"""
            #!/bin/sh
            set -eu
            cat >/dev/null
            trace="\#(trace.path)"
            proj="\#(temp.url.path)"
            case "$*" in
                *--ephemeral*)
                    if grep -q '"first3s"' response.json && ! grep -q '"checks"' response.json; then
                        echo "cold" >> "$trace"
                        printf '%s\n' '\#(coldRead)' > result.json
                    else
                        case "$*" in *repair.jpg*) echo "strip" >> "$trace" ;; esac
                        echo "verdict" >> "$trace"
                        printf '%s\n' '\#(failingVerdict)' > result.json
                    fi
                    echo '{"type":"turn.completed","usage":{"input_tokens":15,"output_tokens":5}}'
                    ;;
                *)
                    n=0
                    if [ -f "$trace" ]; then n=$(grep -c '^author$' "$trace" || true); fi
                    echo "author" >> "$trace"
                    cp "$proj/ver-$n.json" "$proj/scenes/scene-1.json"
                    python3 -c 'import json; p="'"$proj"'/project.json"; d=json.load(open(p)); d["scenes"]=["scene-1"]; json.dump(d, open(p,"w"))'
                    echo '{"type":"thread.started","thread_id":"auth-repairs"}'
                    echo '{"type":"item.completed","item":{"id":"a'"$n"'","type":"agent_message","text":"Cut version '"$n"'."}}'
                    echo '{"type":"turn.completed","usage":{"input_tokens":80,"output_tokens":10}}'
                    ;;
            esac
            """#
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)

        let backend = CodexChatBackend(
            executable: mock, projectPath: temp.url.path, serverCommand: "/unused", session: nil)
        let sink = Events()
        let req = DirectorRequest(brief: "Create an atmospheric philosophical essay opening with music.")
        try await backend.send("Make it for me", attachments: [], context: nil, reviewBrief: nil, directorReview: req) {
            sink.add($0)
        }

        let calls = try String(contentsOf: trace, encoding: .utf8).split(separator: "\n").map(String.init)
        // Initial author + 2 max repairs = 3 author calls; 1 cold read + 3 verdicts.
        #expect(calls.filter { $0 == "author" }.count == 1 + DirectorReview.maxRepairs)
        #expect(calls.filter { $0 == "cold" }.count == 1)
        #expect(calls.filter { $0 == "verdict" }.count == 1 + DirectorReview.maxRepairs)

        #expect(calls.filter { $0 == "strip" }.count == DirectorReview.maxRepairs)

        // Never holds via pendingReview; delivers honest gap notice instead.
        var transcript = ChatTranscript()
        for event in sink.events { transcript.apply(event) }
        #expect(transcript.pendingReview == nil)
        #expect(
            sink.events.contains {
                if case .notice(let s) = $0 { return s.hasPrefix("Director's Eye still flags:") }
                return false
            })
    }

    @Test func firstCutOpenChatDoesNotInjectRandomStudySeed() throws {
        let project = try TempProject("seed-gate")
        defer { project.remove() }
        let note = ChatEditorNote(
            text: "<editor>workspace: motion</editor>", hasArtwork: false, blankMotionProject: true)
        let transcript = ChatTranscript()

        // Make it for me (firstCut -> stages = []) MUST NOT inject a random study seed.
        #expect(ChatController.creativeDirection(editor: note, style: nil, transcript: transcript, stages: []) == nil)
        // World-only stage also MUST NOT inject a random study seed.
        #expect(
            ChatController.creativeDirection(editor: note, style: nil, transcript: transcript, stages: [.world]) == nil)
        // Look stage explicitly enables study exploration.
        let lookSeed = ChatController.creativeDirection(
            editor: note, style: nil, transcript: transcript, stages: [.world, .look])
        #expect(lookSeed != nil)
        #expect(lookSeed?.contains("<creative_direction>") == true)
    }

    @Test func reviewKeepsFeedbackMeaningAfterAnAudioRepair() throws {
        for hadScore in [true, false] {
            var transcript = ChatTranscript()
            let scored = AudioSceneState(roles: ["music"])
            let quiet = AudioSceneState()
            var feedback = ChatItem(kind: .user, text: "No music")
            feedback.audioFeedback = BriefPromise.resolveNegation(feedback.text, against: hadScore ? scored : quiet)
            transcript.items = [ChatItem(kind: .user, text: "Make an essay opening"), feedback]
            let saved = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(transcript))
            let analysis = BriefPromise.extract(from: saved, currentAudio: hadScore ? quiet : scored)
            #expect(analysis.expectsMusic == !hadScore)
            #expect(analysis.explicitSilence == hadScore)
        }
    }

    @Test func negativeFeedbackIsResolvedAgainstCurrentCutState() {
        let scoreless = AudioSceneState(roles: ["sfx", "ambience"], clipCount: 3)
        let scored = AudioSceneState(roles: ["music", "sfx"], clipCount: 2)

        // "2. No music" on a scoreless cut -> missing music.
        let missing = BriefPromise.resolveNegation("2. No music", against: scoreless)
        #expect(missing?.meaning == .missing)
        #expect(missing?.target == "music")

        // "No music" on a scored cut -> remove/keep out.
        let remove = BriefPromise.resolveNegation("No music", against: scored)
        #expect(remove?.meaning == .remove)
        #expect(remove?.target == "music")

        // Explicit silence phrasing on a scoreless cut -> explicitSilence.
        let silence = BriefPromise.resolveNegation("Keep it scoreless, silence only.", against: scoreless)
        #expect(silence?.meaning == .explicitSilence)

        // End-to-end BriefPromise.extract with follow-up feedback against scoreless vs scored cut.
        let scorelessAnalysis = BriefPromise.extract(
            userTurns: [
                "Philosophical essay opening about wanting more.",
                "1. Fake tear\n2. No music\n3. Not cinematic",
            ],
            currentAudio: scoreless)
        #expect(scorelessAnalysis.expectsMusic)
        #expect(!scorelessAnalysis.explicitSilence)
        #expect(scorelessAnalysis.promises.contains { $0.kind == .music })

        let scoredRemovalAnalysis = BriefPromise.extract(
            userTurns: [
                "Philosophical essay opening about wanting more.",
                "No music",
            ],
            currentAudio: scored)
        #expect(!scoredRemovalAnalysis.expectsMusic)
        #expect(scoredRemovalAnalysis.explicitSilence)
        #expect(scoredRemovalAnalysis.promises.contains { $0.kind == .silence })
    }

    @Test func directorEyeSettingHonorsEnvironmentOverrideAndPersistedChoice() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "director-eye-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("chat-settings.json")

        ChatSettings.withOverrideURL(file) {
            // Default is false when unset and env not set.
            #expect(ChatSettings.directorEye(environment: [:]) == false)
            // Env var ARCLIGHT_DIRECTOR_EYE=1 enables when setting is nil.
            #expect(ChatSettings.directorEye(environment: ["ARCLIGHT_DIRECTOR_EYE": "1"]) == true)
            // Explicit persisted false overrides env var.
            ChatSettings.directorEye = false
            #expect(ChatSettings.directorEye(environment: ["ARCLIGHT_DIRECTOR_EYE": "1"]) == false)
            // Explicit persisted true stays true even without env var.
            ChatSettings.directorEye = true
            #expect(ChatSettings.directorEye(environment: [:]) == true)
        }
    }

    @Test func macroFirstRegionHintAppearsBeforeReviewCutAndClearsAfterward() throws {
        let project = try TempProject("macro-hint")
        defer { project.remove() }
        let server = MCPServer(projectPath: project.url.path, chat: true)
        @discardableResult func call(_ name: String, _ args: [String: JSONValue]) throws -> String {
            let tool = try #require(server.tools.first { $0.name == name })
            return try tool.run(args).compactMap { $0["text"]?.string }.joined(separator: "\n")
        }
        try call(
            "scene_create",
            [
                "id": "main", "duration": 4,
                "nodes": [["id": "box", "type": "shape", "width": 200, "height": 200, "x": 400, "y": 300]],
            ])

        // Premature region crop on brand-new rev 1 scene gets non-blocking macro-first hint.
        let before = try call("render_frames", ["scene": "main", "region": [300, 200, 200, 200], "time": 0.5])
        #expect(before.contains("native 1:1 PNG"))
        #expect(before.contains("review_cut"))

        // A region or four arbitrary frames cannot verify an edited cut.
        _ = try call("render_frames", ["scene": "main", "times": [0, 0.1, 0.2, 0.3]])
        #expect(try call("project_check", [:]).contains("review_cut"))
        let external = MCPServer(projectPath: project.url.path)
        let check = try #require(external.tools.first { $0.name == "project_check" })
        #expect(try check.run([:]).first?["text"]?.string == "no problems")
        // After review_cut, subsequent region crops no longer show the hint.
        _ = try call("review_cut", ["scene": "main"])
        let after = try call("render_frames", ["scene": "main", "region": [300, 200, 200, 200], "time": 0.5])
        #expect(after.contains("native 1:1 PNG"))
        #expect(!after.contains("Hint: finish a complete playable cut"))
        #expect(try call("project_check", [:]) == "no problems")
        try call("scene_apply", ["scene": "main", "ops": [["op": "set", "id": "box", "x": 500]]])
        #expect(try call("project_check", [:]).contains("review_cut"))
    }
}
