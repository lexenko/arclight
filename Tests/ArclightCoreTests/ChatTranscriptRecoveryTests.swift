import Foundation
import Testing

@testable import ArclightCore

struct ChatTranscriptRecoveryTests {
    @Test func unfinishedToolsAndApprovalsCloseWithoutResolvingQuestions() {
        var t = ChatTranscript()
        let allow = ChatApproval.Option(id: "allow", name: "Allow", kind: "allow")
        t.apply(.toolStart(id: "done", name: "read", input: ""))
        t.apply(.toolEnd(id: "done", ok: true, summary: "Done", image: nil))
        t.apply(.approval(.init(id: "sent", tool: "render", detail: "", options: [allow])))
        t.resolveApproval("sent", option: allow)
        t.apply(.toolStart(id: "open", name: "read", input: ""))
        t.apply(.approval(.init(id: "pending", tool: "render", detail: "", options: [allow])))
        t.apply(.choice(.init(id: "question", stage: .brief, question: "OK?")))
        t.closeUnfinishedActions()
        #expect(t.items.map(\.ok) == [true, true, false, false, nil])
        #expect(t.pendingApproval == nil)
        #expect(t.pendingChoice?.id == "question")
        let closed = t
        t.closeUnfinishedActions()
        #expect(t == closed)
    }

    @Test func recoveryUsesFileOrderForEqualAndUnsortedDatesAndSkipsExistingSuffixes() throws {
        let origin = Date(timeIntervalSince1970: 1_700_000_000)
        var t = ChatTranscript()
        t.items = [
            ChatItem(id: "a", kind: .user, text: "First", created: origin),
            ChatItem(id: "a#2", kind: .tool, text: "Reserved", created: origin),
            ChatItem(id: "a", kind: .user, text: "Later time", created: origin.addingTimeInterval(8)),
            ChatItem(id: "a", kind: .user, text: "Earlier time", created: origin.addingTimeInterval(3)),
            ChatItem(id: "a", kind: .user, text: "Same time", created: origin.addingTimeInterval(3)),
            ChatItem(id: "a", kind: .tool, text: "Unrelated", created: origin.addingTimeInterval(7)),
        ]
        t.turns = [-1, 0, 1, 3, 5, 8].map {
            ChatTurn(item: "a", backend: .codex, model: nil, started: origin.addingTimeInterval($0))
        }
        let back = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(t))
        #expect(back.items.map(\.id) == ["a", "a#2", "a#3", "a#4", "a#5", "a#6"])
        #expect(back.turns.map(\.item) == ["a#5", "a", "a", "a#5", "a#5", "a#5"])
    }

    @Test func liveChoiceAndRestoredChoiceResolveToTheSameIdentifier() throws {
        var t = ChatTranscript()
        t.items.append(ChatItem(id: "card", kind: .tool, text: "Collision"))
        t.items.append(ChatItem(id: "card#2", kind: .user, text: "Reserved"))
        let choice = ChatChoice(id: "card", stage: .brief, question: "Ready?")
        var stored = t
        stored.items.append(ChatItem(id: choice.id, kind: .choice, text: choice.question, choice: choice))
        let loaded = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(stored))
        t.apply(.choice(choice))
        #expect(t.pendingChoice?.id == "card#3")
        #expect(t.pendingChoice == loaded.pendingChoice)
    }
}
