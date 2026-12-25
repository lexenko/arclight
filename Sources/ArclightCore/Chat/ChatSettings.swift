import Foundation

public enum ChatSettings {
    struct Stored: Codable {
        var model: ChatModel?
        var effort: ChatEffort?
        var backend: ChatBackendKind?
        var cliPath: String?
        var acpPaths: [String: String]?
        var acpModels: [String: String]?
        var hermesPath: String?
        var hermesModel: String?
        var chatBases: [String: String]?
        var chatModels: [String: String]?
        var gatewayModel: String?
        var independentReview: Bool?
        var directorEye: Bool?
        var codexPath: String?
        var codexModel: String?
        var direction: [ChatChoice.Stage]?
        var web: Bool?
    }

    @TaskLocal private static var taskURL: URL?

    public static func withOverrideURL<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try $taskURL.withValue(url, operation: body)
    }

    nonisolated(unsafe) public static var overrideURL: URL? { didSet { memo = nil } }
    nonisolated(unsafe) private static var memo: Stored?
    static var url: URL { taskURL ?? overrideURL ?? AppPaths.support.appendingPathComponent("chat-settings.json") }

    static func read() -> Stored {
        if taskURL != nil {
            return JSONFile.read(Stored.self, from: url) ?? Stored()
        }
        if let m = memo { return m }
        let s = JSONFile.read(Stored.self, from: url) ?? Stored()
        memo = s
        return s
    }

    static func update(_ f: (inout Stored) -> Void) {
        var s = read()
        f(&s)
        if taskURL == nil { memo = s }
        try? JSONFile.write(s, to: url)
    }

    public static var model: ChatModel {
        get { read().model ?? .opus }
        set { update { $0.model = newValue } }
    }

    public static var effort: ChatEffort {
        get { read().effort ?? .medium }
        set { update { $0.effort = newValue } }
    }

    public static var backend: ChatBackendKind {
        get { read().backend ?? .api }
        set { update { $0.backend = newValue } }
    }

    public static var hasExplicitDirection: Bool { read().direction != nil }

    public static var directionStages: [ChatChoice.Stage] {
        get { (read().direction ?? ChatChoice.Stage.direction).filter(ChatChoice.Stage.direction.contains) }
        set { update { $0.direction = ChatChoice.Stage.direction.filter(newValue.contains) } }
    }

    public static var independentReview: Bool {
        get { read().independentReview ?? false }
        set { update { $0.independentReview = newValue } }
    }

    public static var directorEye: Bool {
        get { directorEye(environment: ProcessInfo.processInfo.environment) }
        set { update { $0.directorEye = newValue } }
    }

    public static func directorEye(environment: [String: String]) -> Bool {
        if let stored = read().directorEye { return stored }
        return environment["ARCLIGHT_DIRECTOR_EYE"] == "1"
    }

    public static var webSearch: Bool {
        get { read().web ?? true }
        set { update { $0.web = newValue } }
    }

    public static var cliPath: String {
        get { read().cliPath ?? "" }
        set { update { $0.cliPath = newValue.isEmpty ? nil : newValue } }
    }

    public static var cliChecks: [(ChatBackendKind, String, String)] {
        let values = read()
        let drivers: [ChatBackendKind] = [.hermes, .antigravity, .opencode, .gemini]
        return [(.cli, "claude", cliPath), (.codex, "codex", codexPath)]
            + drivers.compactMap { kind in
                guard let provider = kind.acp else { return nil }
                let path = kind == .hermes ? values.hermesPath : values.acpPaths?[kind.rawValue]
                return (kind, provider.command, path ?? "")
            }
    }

    public static var hermesPath: String {
        get { read().hermesPath ?? "" }
        set { update { $0.hermesPath = newValue } }
    }

    public static var hermesModel: String {
        get { read().hermesModel ?? "" }
        set { update { $0.hermesModel = newValue } }
    }

    public static var acpPath: String {
        get { backend == .hermes ? read().hermesPath ?? "" : read().acpPaths?[backend.rawValue] ?? "" }
        set {
            let kind = backend
            update {
                if kind == .hermes {
                    $0.hermesPath = newValue
                } else {
                    var values = $0.acpPaths ?? [:]; values[kind.rawValue] = newValue; $0.acpPaths = values
                }
            }
        }
    }

    public static var acpModel: String {
        get { backend == .hermes ? read().hermesModel ?? "" : read().acpModels?[backend.rawValue] ?? "" }
        set {
            let kind = backend
            update {
                if kind == .hermes {
                    $0.hermesModel = newValue
                } else {
                    var values = $0.acpModels ?? [:]; values[kind.rawValue] = newValue; $0.acpModels = values
                }
            }
        }
    }

    public static let defaultGatewayModel = "anthropic/claude-sonnet-5.5"

    public static var gatewayModel: String {
        get { read().gatewayModel ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            update { $0.gatewayModel = trimmed.isEmpty ? nil : trimmed }
        }
    }

    public static var codexPath: String {
        get { read().codexPath ?? "" }
        set { update { $0.codexPath = newValue.isEmpty ? nil : newValue } }
    }

    public static var codexModel: String {
        get { read().codexModel ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            update { $0.codexModel = trimmed.isEmpty ? nil : trimmed }
        }
    }

    public static func cliAllowed(
        defaults: UserDefaults = .standard, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        if let v = environment["ARCLIGHT_EXPERIMENTAL_CLI_CHAT"] { return v == "1" || v.lowercased() == "true" }
        return defaults.bool(forKey: cliFlagKey)
    }

    public static let cliFlagKey = "experimental.cliChat"
}
