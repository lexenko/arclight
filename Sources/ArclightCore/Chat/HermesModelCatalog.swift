import Foundation

public struct HermesModelOption: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var provider: String

    public init(id: String, name: String, provider: String = "") {
        self.id = id; self.name = name; self.provider = provider
    }

    public var shortName: String {
        if let r = name.range(of: " · ") { return String(name[r.upperBound...]) }
        return Self.shortId(id)
    }

    public static func shortId(_ id: String) -> String {
        if let colon = id.lastIndex(of: ":") {
            let tail = String(id[id.index(after: colon)...])
            if !tail.isEmpty, tail != "latest" { return tail }
        }
        if let colon = id.firstIndex(of: ":") {
            let tail = String(id[id.index(after: colon)...])
            if !tail.isEmpty { return tail }
        }
        return id
    }
}

public enum HermesModelCatalog {
    public struct Snapshot: Equatable, Sendable {
        public var current: String?
        public var models: [HermesModelOption]
        public init(current: String? = nil, models: [HermesModelOption] = []) {
            self.current = current; self.models = models
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Snapshot] = [:]

    public static func cached(for executable: URL) -> Snapshot? {
        lock.withLock { cache[executable.path] }
    }

    public static func fetch(executable: URL, provider: ACPProvider = .hermes, force: Bool = false) async -> Snapshot {
        if !force, let hit = cached(for: executable) { return hit }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = CLILocator.searchPath(env["PATH"])
        let transport = ProcessTransport(executable: executable, arguments: provider.arguments, environment: env)
        let snap = await probe(transport: transport)
        if !snap.models.isEmpty {
            lock.withLock { cache[executable.path] = snap }
        }
        return snap
    }

    static func probe(transport: MCPTransport) async -> Snapshot {
        let client = HermesChatBackend(
            transport: transport, model: "", effort: .medium,
            projectPath: FileManager.default.temporaryDirectory.path, serverCommand: "", session: nil)
        defer { client.close() }
        return await client.probeModels()
    }

    static func parse(_ modelsObj: JSONValue?) -> Snapshot {
        let current = modelsObj?["currentModelId"]?.string
        let items: [HermesModelOption] = (modelsObj?["availableModels"]?.array ?? []).compactMap { m in
            guard let id = m["modelId"]?.string, !id.isEmpty else { return nil }
            let name = m["name"]?.string ?? id
            let rawDesc = m["description"]?.string ?? ""
            let provider =
                rawDesc
                .replacingOccurrences(of: "Provider: ", with: "")
                .replacingOccurrences(of: " • current", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return HermesModelOption(id: id, name: name, provider: provider)
        }
        return Snapshot(current: current, models: items)
    }
}
