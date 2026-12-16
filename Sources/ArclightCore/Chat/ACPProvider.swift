import Foundation

public enum ACPProvider: String, Sendable {
    case hermes, antigravity, opencode, gemini

    public var command: String { self == .antigravity ? "agy" : rawValue }
    public var arguments: [String] {
        switch self {
        case .antigravity: ["acp", "--stdio"]
        case .gemini: ["--acp"]
        default: ["acp"]
        }
    }
}

extension ChatBackendKind {
    public var acp: ACPProvider? { ACPProvider(rawValue: rawValue) }

    public var title: String {
        switch self {
        case .openAI: "OpenAI API"
        case .openRouter: "OpenRouter"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .llamaCpp: "llama.cpp"
        case .compatible: "Custom OpenAI-compatible"
        case .api: "Anthropic API"
        case .gateway: "Vercel AI Gateway"
        case .codex: "Codex CLI"
        case .cli: "Claude CLI"
        case .hermes: "Hermes"
        case .antigravity: "Antigravity"
        case .opencode: "OpenCode"
        case .gemini: "Gemini CLI"
        }
    }
}
