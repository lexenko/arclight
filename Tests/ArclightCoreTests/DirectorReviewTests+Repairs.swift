import Foundation
import Testing

@testable import ArclightCore

extension DirectorReviewTests {
    private final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ChatEvent] = []
        func add(_ e: ChatEvent) { lock.withLock { list.append(e) } }
        var events: [ChatEvent] { lock.withLock { list } }
    }

    @Test func invalidEvidenceIsRetriedAndStaleRevisionIsRejected() async throws {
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

        // E2E stale revision during reviewer pass -> emits honest gap notice without holding card.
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
}
