import Foundation
import Testing

@testable import ArclightCore

@Suite struct ChatTranscriptPersistenceTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func makeProject() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            "chat-bounds-\(UUID().uuidString).arclight")
    }

    @Test func smallToolInputsPersistVerbatim() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        var t = ChatTranscript()
        t.created = t0
        t.items.append(ChatItem(kind: .user, text: "Add a badge", created: t0))
        let input = ChatPrompt.compact(
            .object([
                "name": .string("badge.svg"),
                "svg": .string("<svg width=\"8\"><rect fill=\"#f00\"/></svg>"),
                "width": .number(640),
                "nested": .object(["path": .string("assets/badge.svg"), "on": .bool(true)]),
            ]))
        t.apply(.toolStart(id: "t1", name: "asset_write", input: input), now: t0)
        t.apply(.toolEnd(id: "t1", ok: true, summary: "Wrote badge.svg", image: nil), now: t0.addingTimeInterval(1))
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        #expect(back == t)
        #expect(back.items[1].input == input)
        let direct = try JSONDecoder().decode(ChatTranscript.self, from: JSONEncoder().encode(t))
        #expect(direct == t)
    }

    @Test func bulkyBase64IsElidedWhileSmallFieldsAndLiveInputSurvive() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let base64 = String(repeating: "iVBORw0KGgo", count: 300_000)
        let input = ChatPrompt.compact(
            .object(["name": .string("photo.jpg"), "base64": .string(base64), "width": .number(1200)]))
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "Save the photo", created: t0))
        t.apply(.toolStart(id: "t1", name: "asset_write", input: input), now: t0)
        t.apply(.toolEnd(id: "t1", ok: true, summary: "Wrote photo.jpg", image: nil), now: t0)
        try t.save(project: dir)
        #expect(t.items[1].input == input)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        let stored = try #require(back.items[1].input)
        #expect(stored.utf8.count <= ChatTranscript.inputLimit)
        let obj = try #require(JSONDecoder().decode(JSONValue.self, from: Data(stored.utf8)).object)
        #expect(obj["name"]?.string == "photo.jpg")
        #expect(obj["width"]?.double == 1200)
        #expect(obj["base64"]?.string == ChatTranscript.elisionNote(base64.utf8.count))
        #expect(!stored.contains("iVBOR"))
        #expect(back.items[1].ok == true && back.items[1].text == "Wrote photo.jpg")
        let bytes = try Data(contentsOf: ChatTranscript.file(t.id, project: dir))
        #expect(bytes.count < 100_000)
    }

    @Test func largeInlineSVGIsElidedWithoutLeakingItsPrefix() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let svg =
            "<svg xmlns=\"http://www.w3.org/2000/svg\">"
            + String(repeating: "<path d=\"M0 0L1 1\"/>", count: 20_000) + "</svg>"
        let input = ChatPrompt.compact(
            .object(["name": .string("plate.svg"), "svg": .string(svg), "width": .number(1200)]))
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "Draw a plate", created: t0))
        t.apply(.toolStart(id: "t1", name: "asset_write", input: input), now: t0)
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        let stored = try #require(back.items[1].input)
        #expect(stored.utf8.count <= ChatTranscript.inputLimit)
        let obj = try #require(JSONDecoder().decode(JSONValue.self, from: Data(stored.utf8)).object)
        #expect(obj["name"]?.string == "plate.svg")
        #expect(obj["svg"]?.string == ChatTranscript.elisionNote(svg.utf8.count))
        #expect(!stored.contains("<svg"))
    }

    @Test func unicodeSurvivesRoundTripAndBulkyUnicodeIsElidedWhole() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let small = ChatPrompt.compact(
            .object(["name": .string("场景 🎬.png"), "note": .string("café \"quoted\" \\ slash\nnewline")]))
        let bulky = String(repeating: "🎬场景é", count: 20_000)
        let input = ChatPrompt.compact(.object(["name": .string("plaque.png"), "data": .string(bulky)]))
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "日本語 🎬 café", created: t0))
        t.apply(.toolStart(id: "s", name: "asset_write", input: small), now: t0)
        t.apply(.toolStart(id: "b", name: "asset_write", input: input), now: t0)
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        #expect(back.items[0].text == "日本語 🎬 café")
        #expect(back.items[1].input == small)
        let stored = try #require(back.items[2].input)
        let obj = try #require(JSONDecoder().decode(JSONValue.self, from: Data(stored.utf8)).object)
        #expect(obj["name"]?.string == "plaque.png")
        #expect(obj["data"]?.string == ChatTranscript.elisionNote(bulky.utf8.count))
        #expect(!stored.contains("🎬"))
    }

    @Test func largeLegacyTranscriptStillDecodesAndMigrates() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let base64 = String(repeating: "QUJD", count: 600_000)
        let input = ChatPrompt.compact(.object(["name": .string("old.png"), "base64": .string(base64)]))
        var t = ChatTranscript()
        t.created = t0
        t.items = [
            ChatItem(kind: .user, text: "Old chat", created: t0),
            ChatItem(
                id: "t1", kind: .tool, text: "Wrote old.png", tool: "asset_write", input: input, ok: true,
                created: t0),
        ]
        // A genuine pre-bounding file: ChatItem still encodes its full input.
        let itemsJSON = String(decoding: try JSONEncoder().encode(t.items), as: UTF8.self)
        let legacyJSON =
            "{\"items\":\(itemsJSON),\"history\":[],\"id\":\"\(t.id)\","
            + "\"created\":\(t0.timeIntervalSinceReferenceDate),\"turns\":[]}"
        let decoded = try JSONDecoder().decode(ChatTranscript.self, from: Data(legacyJSON.utf8))
        #expect(decoded.items[1].input == input)
        let legacy = ChatTranscript.legacyURL(dir)
        try FileManager.default.createDirectory(
            at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: legacy)
        let index = ChatIndex.load(project: dir)
        #expect(index.active == t.id)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        #expect(back.items[0].text == "Old chat")
        #expect(back == t.boundedForPersistence())
        let stored = try #require(back.items[1].input)
        #expect(stored.utf8.count <= ChatTranscript.inputLimit)
        #expect(!stored.contains("QUJD"))
    }

    @Test func bulkyNonJSONInputIsReplacedWithoutAPrefix() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let raw = String(repeating: "iVBORw0KGgo", count: 20_000)
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "hi", created: t0))
        t.apply(.toolStart(id: "t1", name: "asset_write", input: raw), now: t0)
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        #expect(back.items[1].input == ChatTranscript.elisionNote(raw.utf8.count))
    }

    @Test func bulkyInputWithoutLargeStringsIsStillBounded() throws {
        let paths = (0..<4000).map { JSONValue.string("assets/file-\($0).png") }
        let input = ChatPrompt.compact(.object(["paths": .array(paths)]))
        #expect(input.utf8.count > ChatTranscript.inputLimit)
        let bounded = ChatTranscript.boundedInput(input)
        #expect(bounded.utf8.count <= ChatTranscript.inputLimit)
        #expect(bounded == ChatTranscript.elisionNote(input.utf8.count))
    }

    @Test func boundingIsIdempotentAndHonoursTheByteBoundary() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let exact = String(repeating: "a", count: ChatTranscript.inputLimit)
        #expect(ChatTranscript.boundedInput(exact) == exact)
        let over = exact + "a"
        #expect(ChatTranscript.boundedInput(over) == ChatTranscript.elisionNote(over.utf8.count))
        let base64 = String(repeating: "QUJD", count: 500_000)
        let input = ChatPrompt.compact(.object(["name": .string("x.png"), "base64": .string(base64)]))
        let once = ChatTranscript.boundedInput(input)
        #expect(ChatTranscript.boundedInput(once) == once)
        var t = ChatTranscript()
        t.items.append(
            ChatItem(kind: .tool, text: "done", tool: "asset_write", input: input, ok: true, created: t0))
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        try back.save(project: dir)
        #expect(ChatTranscript.load(t.id, project: dir) == back)
    }

    @Test func userTextChoiceAndApprovalStateSurviveBounding() throws {
        let dir = makeProject()
        defer { try? FileManager.default.removeItem(at: dir) }
        let base64 = String(repeating: "QUJD", count: 500_000)
        let input = ChatPrompt.compact(.object(["name": .string("x.png"), "base64": .string(base64)]))
        var t = ChatTranscript()
        t.items.append(ChatItem(kind: .user, text: "Pick a look 🎬", created: t0))
        t.apply(.toolStart(id: "t1", name: "asset_write", input: input), now: t0)
        t.apply(
            .choice(
                ChatChoice(
                    id: "c1", stage: .look, question: "Which look?",
                    answer: ChatChoice.Answer(picked: ["a"]))), now: t0)
        let option = ChatApproval.Option(id: "allow", name: "Allow", kind: "allow")
        t.apply(
            .approval(
                ChatApproval(
                    id: "a1", tool: "terminal", detail: "{\"command\":\"ls\"}", options: [option],
                    answer: "allow")), now: t0)
        t.resolveApproval("a1", option: option)
        try t.save(project: dir)
        let back = try #require(ChatTranscript.load(t.id, project: dir))
        #expect(back.items[0].text == "Pick a look 🎬")
        #expect(back.items[2].choice?.answer?.picked == ["a"])
        #expect(back.items[3].approval?.answer == "allow")
        #expect(back.items[3].ok == true)
        #expect(back.items[3].input == "{\"command\":\"ls\"}")
        #expect(back.pendingChoice == nil)
        let stored = try #require(back.items[1].input)
        #expect(!stored.contains("QUJD"))
    }
}

extension ChatTranscriptPersistenceTests {
    @Test func apiReplayDoesNotKeepAnotherCopyOfInlineArtwork() throws {
        var t = ChatTranscript()
        let payload = String(repeating: "abcde", count: 20000)
        t.history = [
            [
                "role": "assistant",
                "content": [
                    [
                        "type": "tool_use", "name": "asset_write", "id": "a",
                        "input": ["name": "logo", "base64": .string(payload)],
                    ]
                ],
            ],
            ["role": "user", "content": [["type": "tool_result", "tool_use_id": "a", "content": "saved"]]],
        ]
        let bytes = try JSONEncoder().encode(t)
        #expect(bytes.count < 1024)
        let saved = try JSONDecoder().decode(ChatTranscript.self, from: bytes)
        #expect(saved.history == ChatTranscript.compactHistory(t.history))
        #expect(saved.history.last == t.history.last)
        #expect(saved.history.first?["content"]?.array?.first?["id"]?.string == "a")
        #expect(t.history.first?["content"]?.array?.first?["input"]?["base64"]?.string == payload)
    }
}
