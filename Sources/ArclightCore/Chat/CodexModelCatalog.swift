import Foundation

public struct CodexModelOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var contextWindow: Int?
    public var inputModalities: [String]?

    public init(
        id: String, name: String, summary: String = "", contextWindow: Int? = nil, inputModalities: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.contextWindow = contextWindow
        self.inputModalities = inputModalities
    }
}

public enum CodexModelCatalog {
    public struct Snapshot: Equatable, Sendable {
        public var current: String?
        public var models: [CodexModelOption]

        public init(current: String? = nil, models: [CodexModelOption] = fallbackModels) {
            self.current = current
            self.models = models
        }
    }

    public static let fallbackModels: [CodexModelOption] = [
        CodexModelOption(
            id: "gpt-5.4", name: "GPT-5.4", summary: "Frontier coding & reasoning", contextWindow: 1_050_000),
        CodexModelOption(
            id: "gpt-5.3-codex", name: "GPT-5.3 Codex", summary: "Fast autonomous coding", contextWindow: 400_000),
        CodexModelOption(
            id: "gpt-5.2-codex", name: "GPT-5.2 Codex", summary: "Long-horizon coding", contextWindow: 400_000),
        CodexModelOption(
            id: "gpt-5.1-codex-max", name: "GPT-5.1 Codex Max", summary: "Deep reasoning & coding",
            contextWindow: 400_000),
        CodexModelOption(
            id: "gpt-5.1-codex-mini", name: "GPT-5.1 Codex Mini", summary: "Fastest & lightest", contextWindow: 400_000),
        CodexModelOption(id: "o3", name: "o3", summary: "Reasoning model", contextWindow: 200_000),
    ]

    public static func load(
        codexHome: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Snapshot {
        let home = resolveHome(codexHome: codexHome, environment: environment)
        let current = parseConfigModel(at: home.appendingPathComponent("config.toml"))
        var models = parseModelsCache(at: home.appendingPathComponent("models_cache.json"))
        if models.isEmpty {
            models = fallbackModels
        } else if let current, !models.contains(where: { $0.id == current }) {
            let extra = CodexModelOption(
                id: current,
                name: shortName(current) ?? current,
                summary: "Configured in config.toml",
                contextWindow: contextWindow(for: current, in: Snapshot(current: nil, models: models)))
            models.insert(extra, at: 0)
        }
        return Snapshot(current: current, models: models)
    }

    public static func displayName(for id: String, in catalog: Snapshot) -> String {
        if let hit = catalog.models.first(where: { $0.id == id }) { return hit.name }
        if let hit = fallbackModels.first(where: { $0.id == id }) { return hit.name }
        return id
    }

    public static func shortName(_ id: String) -> String? {
        fallbackModels.first { id == $0.id || id.hasPrefix($0.id) }?.name
    }

    public static func contextWindow(for id: String, in catalog: Snapshot? = nil) -> Int? {
        if let c = catalog?.models.first(where: { id == $0.id || id.hasPrefix($0.id) })?.contextWindow { return c }
        return fallbackModels.first { id == $0.id || id.hasPrefix($0.id) }?.contextWindow
    }

    static func resolveHome(codexHome: URL?, environment: [String: String]) -> URL {
        if let codexHome { return codexHome }
        if let raw = environment["CODEX_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }

    static func parseConfigModel(at url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = stripTomlComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") { break }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard key == "model" else { continue }
            let rhs = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if let value = unquoteTomlString(rhs), !value.isEmpty { return value }
        }
        return nil
    }

    private static func stripTomlComment(_ line: String) -> String {
        var quote: Character?
        var escaped = false
        for (i, ch) in zip(line.indices, line) {
            if escaped { escaped = false; continue }
            if quote == "\"" && ch == "\\" { escaped = true; continue }
            if quote == nil {
                if ch == "#" { return String(line[..<i]) }
                if ch == "\"" || ch == "'" { quote = ch }
            } else if ch == quote {
                quote = nil
            }
        }
        return line
    }

    private static func unquoteTomlString(_ s: String) -> String? {
        guard let q = s.first, q == "\"" || q == "'", s.last == q, s.count >= 2 else { return nil }
        return String(s.dropFirst().dropLast())
    }

    static func parseModelsCache(at url: URL) -> [CodexModelOption] {
        guard let data = try? Data(contentsOf: url),
            let root = try? JSONDecoder().decode(JSONValue.self, from: data),
            let list = root["models"]?.array
        else { return [] }
        let listed = list.filter {
            let v = $0["visibility"]?.string
            return v == nil || v == "list"
        }
        let source = listed.isEmpty ? list : listed
        var seen: Set<String> = []
        var out: [CodexModelOption] = []
        for entry in source {
            guard let slug = entry["slug"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                !slug.isEmpty, seen.insert(slug).inserted
            else { continue }
            let display = entry["display_name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let desc = entry["description"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let ctx = entry["context_window"]?.double.map(Int.init)
            out.append(
                CodexModelOption(
                    id: slug,
                    name: (display?.isEmpty == false ? display : nil) ?? slug,
                    summary: desc ?? "",
                    contextWindow: ctx, inputModalities: entry["input_modalities"]?.array?.compactMap(\.string)))
        }
        return out
    }
}
