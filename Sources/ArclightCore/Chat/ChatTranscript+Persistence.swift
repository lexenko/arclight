import Foundation

extension ChatTranscript {
    enum CodingKeys: String, CodingKey {
        case items, history, historyDestination, cliSession, plan, id, created, updated, name, turns, firstCut
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([ChatItem].self, forKey: .items) ?? []
        historyDestination = try c.decodeIfPresent(String.self, forKey: .historyDestination)
        history = try c.decodeIfPresent([JSONValue].self, forKey: .history) ?? []
        cliSession = try c.decodeIfPresent(String.self, forKey: .cliSession)
        firstCut = try c.decodeIfPresent(Bool.self, forKey: .firstCut)
        plan = try? c.decodeIfPresent(ChatPlan.self, forKey: .plan)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        updated = try c.decodeIfPresent(Date.self, forKey: .updated)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        turns = (try? c.decodeIfPresent([ChatTurn].self, forKey: .turns)) ?? []
        ChatItemIDs.repair(items: &items, turns: &turns)
        restoreLegacyReviewHolds()
    }

    public func encode(to encoder: Encoder) throws {
        let t = boundedForPersistence()
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t.items, forKey: .items)
        try c.encode(t.history, forKey: .history)
        try c.encodeIfPresent(t.historyDestination, forKey: .historyDestination)
        try c.encodeIfPresent(t.cliSession, forKey: .cliSession)
        try c.encodeIfPresent(t.plan, forKey: .plan)
        try c.encodeIfPresent(t.firstCut, forKey: .firstCut)
        try c.encode(t.id, forKey: .id)
        try c.encode(t.created, forKey: .created)
        try c.encodeIfPresent(t.updated, forKey: .updated)
        try c.encodeIfPresent(t.name, forKey: .name)
        try c.encode(t.turns, forKey: .turns)
    }

    public static func folder(_ project: URL) -> URL {
        project.appendingPathComponent(ProjectLayout.hiddenFolder).appendingPathComponent("chats")
    }

    public static func file(_ id: String, project: URL) -> URL { folder(project).appendingPathComponent("\(id).json") }

    static func legacyURL(_ project: URL) -> URL {
        project.appendingPathComponent(ProjectLayout.hiddenFolder).appendingPathComponent("chat.json")
    }

    public static func load(_ id: String, project: URL) -> ChatTranscript? {
        guard (try? validate(id)) != nil else { return nil }
        return JSONFile.read(ChatTranscript.self, from: file(id, project: project))
    }

    public func save(project: URL) throws {
        guard !items.isEmpty else { return }
        try Self.validate(id)
        try JSONFile.write(self, to: Self.file(id, project: project), encoder: JSONEncoder())
    }

    static let inputLimit = 16_384
    static let valueLimit = 2_048

    func boundedForPersistence() -> ChatTranscript {
        var copy = self
        copy.history = Self.compactHistory(history)
        copy.items = items.map { item in
            guard item.kind == .tool, let input = item.input else { return item }
            let bounded = Self.boundedInput(input)
            guard bounded != input else { return item }
            var item = item
            item.input = bounded
            return item
        }
        return copy
    }

    // The API stores a second copy of tool calls alongside the visible chat rows.
    // Keep call IDs, results, user attachments and editable scene JSON intact.
    static func compactHistory(_ history: [JSONValue]) -> [JSONValue] {
        APIChatBackend.trimOldToolImages(history).map { message in
            guard message["role"]?.string == "assistant", var blocks = message["content"]?.array else { return message }
            var changed = false
            for i in blocks.indices {
                guard blocks[i]["type"]?.string == "tool_use", let name = blocks[i]["name"]?.string,
                    ["asset_write", "symbol_save", "workspace_tool"].contains(name),
                    var input = blocks[i]["input"]?.object
                else { continue }
                let nested = name == "workspace_tool"
                if nested && input["name"]?.string != "symbol_save" { continue }
                var fields = nested ? input["arguments"]?.object ?? [:] : input
                let keys = name == "asset_write" ? ["base64", "svg"] : ["path"]
                guard keys.contains(where: { (fields[$0]?.string?.utf8.count ?? 0) > inputLimit }) else { continue }
                for key in keys {
                    if let value = fields[key]?.string, value.utf8.count > inputLimit {
                        fields[key] = .string(elisionNote(value.utf8.count))
                    }
                }
                if nested { input["arguments"] = .object(fields) } else { input = fields }
                var block = blocks[i].object ?? [:]
                block["input"] = .object(input)
                blocks[i] = .object(block)
                changed = true
            }
            guard changed else { return message }
            var updated = message.object ?? [:]
            updated["content"] = .array(blocks)
            return .object(updated)
        }
    }

    // Bulky payloads (base64 assets, inline SVG) are elided whole, never truncated, so no
    // fragment of the payload survives on disk or in the reopened chat.
    static func boundedInput(_ input: String) -> String {
        guard input.utf8.count > inputLimit else { return input }
        if let value = try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8)) {
            let compact = ChatPrompt.compact(elidingBulkyStrings(value))
            if compact.utf8.count <= inputLimit { return compact }
        }
        return elisionNote(input.utf8.count)
    }

    private static func elidingBulkyStrings(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let s): return s.utf8.count > valueLimit ? .string(elisionNote(s.utf8.count)) : value
        case .array(let a): return .array(a.map { elidingBulkyStrings($0) })
        case .object(let o): return .object(o.mapValues { elidingBulkyStrings($0) })
        default: return value
        }
    }

    static func elisionNote(_ bytes: Int) -> String {
        if bytes < 1024 { return "<elided \(bytes) B>" }
        if bytes < 1_048_576 { return "<elided \(bytes / 1024) KB>" }
        return String(format: "<elided %.1f MB>", Double(bytes) / 1_048_576)
    }

    fileprivate static func validate(_ id: String) throws {
        try SafeName.component(id, what: "chat id")
        guard id.lowercased() != "index" else { throw ModelError.invalid("Reserved chat id") }
    }

    public static func delete(_ id: String, project: URL) throws {
        try validate(id)
        do { try FileManager.default.removeItem(at: file(id, project: project)) } catch let error as CocoaError
            where error.code == .fileNoSuchFile
        { return }
    }
}

public struct ChatIndex: Codable, Equatable, Sendable {
    public var active: String?
    public var chats: [ChatTranscript.Summary] = []

    public init() {}

    static func url(_ project: URL) -> URL { ChatTranscript.folder(project).appendingPathComponent("index.json") }

    public static func load(project: URL) -> ChatIndex {
        let fm = FileManager.default
        var index = JSONFile.read(ChatIndex.self, from: url(project)) ?? ChatIndex()
        let legacy = ChatTranscript.legacyURL(project)
        if let t = JSONFile.read(ChatTranscript.self, from: legacy) {
            if t.items.isEmpty {
                try? fm.removeItem(at: legacy)
            } else if (try? ChatTranscript.validate(t.id)) != nil {
                let file = ChatTranscript.file(t.id, project: project)
                if !fm.fileExists(atPath: file.path) {
                    // Keep the original for another attempt if storage is unavailable.
                    do { try t.save(project: project); index.active = t.id } catch { return index }
                }
                // save() elides bulky tool inputs, so compare against the bounded form.
                if ChatTranscript.load(t.id, project: project) == t.boundedForPersistence() {
                    try? fm.removeItem(at: legacy)
                }
            }
        }
        let files =
            (try? fm.contentsOfDirectory(at: ChatTranscript.folder(project), includingPropertiesForKeys: nil)) ?? []
        let ids = Set(
            files.filter { $0.pathExtension == "json" && $0.lastPathComponent != "index.json" }
                .map { $0.deletingPathExtension().lastPathComponent })
        let before = index
        index.chats.removeAll { !ids.contains($0.id) }
        for id in ids.subtracting(index.chats.map(\.id)) {
            if var t = ChatTranscript.load(id, project: project) { t.id = id; index.chats.append(t.summary) }
        }
        index.chats.sort { $0.date > $1.date }
        if let a = index.active, !ids.contains(a) { index.active = nil }
        if index != before { try? index.save(project: project) }  // Rebuildable from the transcripts.
        return index
    }

    public func save(project: URL) throws { try JSONFile.write(self, to: Self.url(project), encoder: JSONEncoder()) }

    public mutating func note(_ s: ChatTranscript.Summary) {
        chats.removeAll { $0.id == s.id }
        chats.append(s)
        chats.sort { $0.date > $1.date }
    }
}
