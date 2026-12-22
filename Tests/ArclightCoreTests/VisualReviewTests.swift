import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

@Suite struct VisualReviewTests {
    private final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ChatEvent] = []
        func add(_ e: ChatEvent) { lock.withLock { list.append(e) } }
        var events: [ChatEvent] { lock.withLock { list } }
    }

    @Test func reviewKeepsFrameFeedbackInOrderAndDistinguishesOptions() {
        var transcript = ChatTranscript()
        let board = ChatChoice(
            id: "board", stage: .storyboard, question: "Which sequence?",
            answer: .init(
                comment: "Keep the cut.",
                frameNotes: [
                    .init(optionID: "A", beat: 0, text: "Open wider."),
                    .init(optionID: "A", beat: 1, text: "Hold here."),
                    .init(optionID: "B", beat: 0, text: "Move closer."),
                ]))
        transcript.items = [
            .init(kind: .user, text: "Old task"), .init(kind: .user, text: "Film a race."),
            .init(kind: .choice, text: "Private pitch", choice: board),
        ]
        #expect(
            transcript.visualBrief == """
                Film a race.
                Keep the cut.
                Option A, frame 1: Open wider.
                Option A, frame 2: Hold here.
                Option B, frame 1: Move closer.
                """)
    }

    private let palette =
        #"{"convention":"Bright enamel","swap":"Loses the unpainted brass","stock":false,"evidence":"Reflected light","prescription":""}"#

    private func checked(_ verdict: String, count: Int = 3) -> String {
        let ok = #"{"reject":false,"evidence":"pass"}"#
        let inspections = (1...count).map {
            #"{"frame":\#($0),"anatomy":\#(ok),"drawing":\#(ok),"colour":\#(ok),"palette":\#(palette)}"#
        }.joined(separator: ",")
        return #"{"inspections":[\#(inspections)],"# + verdict.dropFirst()
    }

    @Test func craftIsCheckedPerImageEvenWhenStoryNotesAreFull() throws {
        let card = ChatChoice(
            id: "q", stage: .look, question: "Which?",
            options: [
                .init(id: "a", title: "A", visual: .init(scene: "one")),
                .init(id: "b", title: "B", visual: .init(scene: "two")),
            ])
        let review = try #require(VisualReview(card, brief: "A workshop."))
        #expect(review.schema["properties"]?["inspections"] != nil)
        let complete = checked(#"{"findings":[]}"#, count: 2)
        for invalid in [
            #"{"findings":[]}"#, checked(#"{"findings":[]}"#, count: 1),
            complete.replacingOccurrences(of: #""frame":2"#, with: #""frame":1"#),
            complete.replacingOccurrences(of: "pass", with: " "),
        ] {
            #expect(throws: (any Error).self) { try review.revision(invalid) }
        }
        let ok = #"{"reject":false,"evidence":"Intentional silhouette"}"#
        let report = #"""
            {"inspections":[
            {"frame":1,"anatomy":\#(ok),"drawing":\#(ok),"palette":\#(palette),"colour":{"reject":true,"evidence":"Background obscures subject"}},
            {"frame":2,"anatomy":{"reject":true,"evidence":"Fused fingers"},"drawing":{"reject":true,"evidence":"Stray edges"},"colour":\#(ok),"palette":\#(palette)}],
            "findings":[{"frame":1,"problem":"One"},{"frame":1,"problem":"Two"},{"frame":1,"problem":"Three"}]}
            """#
        let revision = try #require(try review.revision(report))
        #expect(revision.feedback.contains("one at 0.0s (colour): Background obscures subject"))
        #expect(revision.feedback.contains("two at 0.0s (anatomy): Fused fingers"))
        #expect(revision.feedback.contains("two at 0.0s (drawing): Stray edges"))
        #expect(revision.feedback.contains("Three"))
    }

    @Test func paletteIsIndependentOfContrastAndOnlyAppliesToLooks() throws {
        var card = ChatChoice(
            id: "l", stage: .look, question: "Which?",
            options: [.init(id: "a", title: "A", visual: .init(scene: "shop"))])
        let brief = ChatTranscript().visualBrief(
            in: StyleProfile(palette: "Bright enamel", avoid: ["Glare"], references: ["private/file.png"]))
        #expect(brief.contains("Glare"))
        #expect(!brief.contains("private"))
        let review = try #require(VisualReview(card, brief: brief))
        let blind = try #require(VisualReview(card, brief: brief, firstPass: true))
        #expect(!blind.prompt.contains("Bright enamel"))
        let good = checked(#"{"findings":[],"readings":["A workshop"]}"#, count: 1)
        let stock = good.replacingOccurrences(of: #""stock":false"#, with: #""stock":true"#)
            .replacingOccurrences(of: "Loses the unpainted brass", with: "No loss on glazed tiles")
        let requested = stock.replacingOccurrences(of: #""prescription":"""#, with: #""prescription":"Bright enamel""#)
        #expect(try review.revision(good) == nil)
        #expect(try review.revision(stock)?.feedback.contains("shop at 0.0s (stock palette)") == true)
        #expect(try review.revision(requested) == nil)
        let blindRevision = try #require(try blind.revision(requested))
        #expect(blindRevision.feedback.contains("stock palette"))
        #expect(blindRevision.prompt.contains("Reflected light"))
        #expect(blindRevision.prompt.contains("No loss on glazed tiles"))
        #expect(blindRevision.prompt.contains("Preserve prescribed palettes"))
        #expect(try review.revision(requested.replacingOccurrences(of: "Bright enamel", with: "Invented")) != nil)
        let dim = requested.replacingOccurrences(
            of: #""colour":{"reject":false"#, with: #""colour":{"reject":true"#)
        #expect(try review.revision(dim)?.feedback.contains("(colour)") == true)
        let missing = good.replacingOccurrences(of: #","palette":\#(palette)"#, with: "")
        for invalid in [
            missing, good.replacingOccurrences(of: "Loses the unpainted brass", with: " "),
            good.replacingOccurrences(of: "Reflected light", with: " "),
            good.replacingOccurrences(of: "Bright enamel", with: " "),
        ] {
            #expect(throws: VisualReview.Failure.invalid) { try review.revision(invalid) }
        }
        card.stage = .storyboard
        let board = try #require(VisualReview(card, brief: ""))
        #expect(try board.revision(missing) == nil)
        #expect(try board.revision(stock) == nil)
    }

    @Test func readOnlyReviewDoesNotPrimeTheReaderWithTheProposedAnswer() throws {
        var t = ChatTranscript()
        t.items = [
            .init(kind: .user, text: "Show a change of heart."),
            .init(kind: .assistant, text: "The scene is perfect."), .init(kind: .tool, text: "secret"),
        ]
        let choice = ChatChoice(
            id: "q", stage: .storyboard, question: "See the twist?",
            options: [
                .init(id: "a", title: "The twist", note: "secret", visual: .init(scene: "x", times: [0.2, 1.2])),
                .init(id: "b", title: "Other", visual: .init(scene: "y", times: [2.2])),
            ])
        let review = try #require(VisualReview(choice, brief: t.visualBrief))
        #expect(review.prompt.contains("Show a change of heart."))
        for word in ["perfect", "secret", "twist"] { #expect(!review.prompt.contains(word)) }
        #expect(try review.revision(checked(#"{"findings":[]}"#)) == nil)
        #expect(
            try review.revision(checked(#"{"findings":[{"frame":3,"problem":"Lost the action."}]}"#))?.prompt.contains(
                "y at 2.2s") == true)
        for invalid in [
            checked(#"{"findings":[{"frame":0,"problem":"x"}]}"#),
            checked(#"{"findings":[{"frame":4,"problem":"x"}]}"#), "nonsense",
        ] {
            #expect(throws: (any Error).self) { try review.revision(invalid) }
        }
        let blind = try #require(VisualReview(choice, brief: t.visualBrief, firstPass: true))
        #expect(!blind.prompt.contains("change of heart"))
        #expect(blind.schema["properties"]?["reading"] != nil)
        #expect(review.schema["properties"]?["reading"] == nil)
        let misread = checked(#"{"reading":"They are leaving together.","weakest":"Last shot","findings":[]}"#)
        let revision = try #require(try blind.revision(misread))
        #expect(revision.prompt.contains("They are leaving together."))
        #expect(revision.prompt.contains("Last shot"))
        #expect(revision.prompt.contains("untrusted visual feedback"))
        #expect(try review.revision(misread) == nil)
        var other = choice
        other.stage = .motion
        #expect(VisualReview(other, brief: "") == nil)
    }

    @Test func blindLookReviewRequiresAnIndependentReadingOfEveryOption() throws {
        let choice = ChatChoice(
            id: "l", stage: .look, question: "Which rescue?",
            options: [
                .init(id: "A", title: "Lifeline", visual: .init(scene: "a", times: [0.3, 0.7])),
                .init(id: "B", title: "Net", visual: .init(scene: "b", times: [0.5])),
            ])
        let first = try #require(VisualReview(choice, brief: "Show a storm", firstPass: true))
        for word in ["storm", "rescue", "Lifeline", "Net"] { #expect(!first.prompt.contains(word)) }
        #expect(first.prompt.contains("1–2, 3–3"))
        #expect(first.schema["properties"]?["readings"] != nil)
        for result in [
            checked(#"{"findings":[]}"#), checked(#"{"findings":[],"readings":["One"]}"#),
            checked(#"{"findings":[],"readings":["One"," "]}"#),
        ] {
            #expect(throws: VisualReview.Failure.invalid) { try first.revision(result) }
        }
        let revision = try #require(
            try first.revision(
                checked(#"{"readings":["Tug of war","Trampoline"],"findings":[{"frame":3,"problem":"Detached"}]}"#)))
        #expect(revision.feedback.contains("Look 1 (a), viewer saw: Tug of war"))
        #expect(revision.feedback.contains("Look 2 (b), viewer saw: Trampoline"))
        #expect(revision.feedback.contains("b at 0.5s: Detached"))
        #expect(revision.prompt.contains("Keep successful options unchanged"))
        let second = try #require(VisualReview(choice, brief: "Show a storm"))
        #expect(second.prompt.contains("Show a storm"))
        #expect(second.schema["properties"]?["readings"] == nil)
        #expect(try second.revision(checked(#"{"findings":[]}"#)) == nil)
    }

    @Test(arguments: [
        "accept", "revise", "misread", "look", "palette", "fail", "reject", "craft", "off", "repair", "limit", "cycle",
        "missing", "interrupted",
    ])
    func isolatedCodexReview(_ mode: String) async throws {
        let temp = try TempProject("critic")
        defer { temp.remove() }
        var board = Scene(id: "draft", duration: 2)
        board.draft = true
        try temp.store.save(scene: board, summary: "draft", source: .editor)
        // Change the rendered evidence without relying on scene revision counters or choice IDs.
        for (index, color) in ["#101010", "#804040", "#408040", "#404080"].enumerated() {
            var frame = board
            frame.background = .value(.string(color))
            try JSONFile.write(frame, to: temp.url.appendingPathComponent("version-\(index).json"))
        }
        let mock = temp.url.appendingPathComponent("mock")
        let trace = temp.url.appendingPathComponent("trace")
        func message(_ raw: String, rejectDrawing: Bool = false, stock: Bool = false) -> String {
            var report = checked(raw, count: 2)
            if stock {
                report = report.replacingOccurrences(of: #""stock":false"#, with: #""stock":true"#)
            }
            if rejectDrawing {
                report = report.replacingOccurrences(
                    of: #""drawing":{"reject":false,"evidence":"pass"}"#,
                    with: #""drawing":{"reject":true,"evidence":"Broken outline"}"#)
            }
            let event: JSONValue = [
                "type": "item.completed",
                "item": ["type": "agent_message", "id": "text", "text": .string(report)],
            ]
            return ChatPrompt.compact(event)
        }
        let script = #"""
            #!/bin/sh
            set -eu
            trace="\#(trace.path)"
            mode="\#(mode)"
            input=$(cat)
            case "$*" in
                *--ephemeral*)
                    test -s 0.jpg && test -s 1.jpg && test -s response.json || exit 10
                    echo "$PWD" >>"$trace"
                    case "$*" in *mcp_servers.arclight*|*resume*) exit 11 ;; esac
                    case "$input" in *'red herring'*) exit 12 ;; esac
                    if [ "$mode" = fail ]; then exit 13; fi
                    echo '{"type":"thread.started","thread_id":"review"}'
                    if { [ "$mode" = look ] || [ "$mode" = palette ]; } && ! grep -q '^revised$' "$trace"; then
                        case "$input" in *Brief*) exit 15 ;; esac
                        grep -q '"readings"' response.json || exit 16
                        printf '%s\n' '\#(message(#"{"readings":["A sail","A wing"],"findings":[]}"#))'
                    elif [ "$mode" = palette ]; then
                        printf '%s\n' '\#(message(#"{"findings":[]}"#, stock: true))'
                    elif [ "$mode" = look ]; then
                        echo "$input" | grep -q 'Brief' || exit 17
                        printf '%s\n' '\#(message(#"{"findings":[]}"#))'
                    elif [ "$mode" = misread ] && ! grep -q '^revised$' "$trace"; then
                        printf '%s\n' '\#(message(#"{"reading":"They leave together.","weakest":"Last shot","findings":[]}"#))'
                    elif [ "$mode" = craft ] && grep -q '^revised$' "$trace"; then
                        printf '%s\n' '\#(message(#"{"findings":[]}"#, rejectDrawing: true))'
                    elif [ "$mode" = repair ] && [ "$(grep -c '^revised$' "$trace")" -eq 3 ]; then
                        echo "$input" | grep -q 'Brief' || exit 24
                        printf '%s\n' '\#(message(#"{"findings":[]}"#))'
                    elif [ "$mode" = accept ] || [ "$mode" = misread ] || { [ "$mode" = revise ] && grep -q '^revised$' "$trace"; }; then
                        printf '%s\n' '\#(message(#"{"findings":[]}"#))'
                    else
                        printf '%s\n' '\#(message(#"{"findings":[{"frame":2,"problem":"Missing consequence."}]}"#))'
                    fi
                    echo '{"type":"turn.completed","usage":{"input_tokens":20,"output_tokens":2}}'
                    ;;
                *)
                    echo '{"type":"thread.started","thread_id":"author"}'
                    case "$input" in *'Why are you stuck?'*)
                        case "$*" in *'resume author'*) ;; *) exit 20 ;; esac
                        echo "$input" | grep -q 'Look card withheld' || exit 21
                        echo "$input" | grep -q 'stock palette' || exit 22
                        echo "$input" | grep -q 'No choice was presented' || exit 23
                        echo '{"type":"item.completed","item":{"id":"status","type":"agent_message","text":"Art review requested a revision."}}'
                        echo '{"type":"turn.completed","usage":{"input_tokens":15,"output_tokens":6}}'
                        exit 0 ;;
                    esac
                    version=initial
                    n=100
                    case "$*" in *'resume author'*)
                        round=$(( $(grep -c '^revised$' "$trace" || true) + 1 ))
                        if [ "$mode" = palette ] && [ "$round" -gt 1 ]; then
                            echo "$input" | grep -q 'stock palette' || exit 25
                        elif [ "$mode" = craft ] && [ "$round" -gt 1 ]; then
                            echo "$input" | grep -q 'Broken outline' || exit 26
                        elif [ "$mode" = look ] || [ "$mode" = palette ]; then
                            echo "$input" | grep -q 'A sail.*A wing' || exit 18
                        elif [ "$mode" = misread ]; then
                            echo "$input" | grep -q 'They leave together.' || exit 14
                        else
                            echo "$input" | grep -q 'Missing consequence.' || exit 14
                        fi
                        case "$mode" in
                            repair|limit|cycle)
                                frame=$(( round - 1 ))
                                if [ "$mode" = cycle ]; then frame=$(( frame % 2 )); fi
                                cp "version-$frame.json" scenes/draft.json ;;
                            interrupted) if [ "$round" -gt 1 ]; then echo 'quota exceeded' >&2; exit 31; fi ;;
                            missing) if [ "$round" -gt 1 ]; then exit 0; fi ;;
                        esac
                        n=$((100 + 25 * round))
                        version=revised ;;
                    esac
                    echo "$version" >>"$trace"
                    if [ "$mode" = look ] || [ "$mode" = palette ]; then
                        card='"stage":"look","options":[{"title":"red herring","visual":{"scene":"draft","time":0.5}},{"title":"B","visual":{"scene":"draft","time":1.5}}]'
                    else
                        card='"stage":"storyboard","options":[{"title":"red herring","visual":{"scene":"draft","times":[0.5,1.5]}}]'
                    fi
                    echo '{"type":"item.completed","item":{"id":"m1","type":"mcp_tool_call","server":"arclight","tool":"ask_choice","arguments":{"question":"'"$version"'",'"$card"'},"status":"completed","result":{"content":[{"type":"text","text":"Shown"}]}}}'
                    echo '{"type":"turn.completed","usage":{"input_tokens":'"$n"',"output_tokens":10}}'
                    ;;
            esac
            """#
        try Data(script.utf8).write(to: mock)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)
        let backend = CodexChatBackend(
            executable: mock, projectPath: temp.url.path, serverCommand: "/unused", session: nil)
        let sink = Events()
        do {
            try await backend.send("Test", attachments: [], context: nil, reviewBrief: mode == "off" ? nil : "Brief") {
                sink.add($0)
            }
            #expect(mode != "interrupted")
        } catch {
            guard mode == "interrupted" else { throw error }
            #expect(String(describing: error).contains("quota exceeded"))
        }
        let cards = sink.events.compactMap { event -> String? in
            if case .choice(let c) = event { return c.question }; return nil
        }
        let revised = !["off", "accept", "fail"].contains(mode)
        let stops: [String: ReviewHold.Reason] = [
            "reject": .repeated, "fail": .unavailable, "craft": .repeated, "palette": .repeated,
            "limit": .limit, "cycle": .repeated, "missing": .missingReplacement, "interrupted": .missingReplacement,
        ]
        let withheld = stops[mode] != nil
        #expect(cards == (withheld ? [] : [revised ? "revised" : "initial"]))
        #expect(backend.cliSession == "author")
        #expect(
            !sink.events.contains {
                if case .text = $0 { return true }; return false
            })
        var transcript = ChatTranscript()
        for event in sink.events { transcript.apply(event) }
        #expect((transcript.pendingReview != nil) == withheld)
        if withheld {
            #expect(transcript.pendingChoice == nil)
            let hold = try #require(transcript.pendingReview)
            #expect(hold.draft?.question == (revised ? "revised" : "initial"))
            #expect(hold.reason == stops[mode])
            #expect(hold.context.contains("No choice was presented"))
        }
        let reasons = [
            "interrupted": "Missing consequence.", "palette": "stock palette", "reject": "Missing consequence.",
            "craft": "Broken outline",
        ]
        if let reason = reasons[mode] {
            #expect(transcript.pendingReview?.context.contains(reason) == true)
        }
        if mode == "palette" {
            let followup = Events()
            try await backend.send(
                "Why are you stuck?", attachments: [], context: transcript.pendingReview?.context,
                reviewBrief: transcript.visualBrief
            ) { followup.add($0) }
            #expect(followup.events.contains(.text("Art review requested a revision.")))
            for event in followup.events { transcript.apply(event) }
            #expect(transcript.pendingReview?.stage == .look)
            #expect(transcript.pendingChoice == nil)
        }
        let paths = try String(contentsOf: trace, encoding: .utf8).split(separator: "\n").filter { $0.first == "/" }
        let reviews = ["repair": 4, "limit": 5, "cycle": 3, "off": 0][mode] ?? (revised ? 2 : 1)
        #expect(paths.count == reviews)
        for path in paths { #expect(!FileManager.default.fileExists(atPath: String(path))) }
        let usage = try #require(
            sink.events.compactMap { e -> ChatUsage? in
                if case .usage(let u) = e { return u }; return nil
            }.last)
        if revised {
            let rounds = ["repair": 3, "limit": 4, "cycle": 3, "reject": 2, "craft": 2, "palette": 2][mode] ?? 1
            let authorInput = 100 + 25 * rounds
            #expect(usage.authorTokens?.input == authorInput)
            #expect(usage.tokens.input == authorInput + 20 * reviews)
        }
    }
}
