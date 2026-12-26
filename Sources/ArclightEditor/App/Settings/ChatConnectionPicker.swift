import ArclightCore
import SwiftUI

enum ChatProviderGroup: String, CaseIterable {
    case apps = "CLI apps"
    case cloud = "API keys"
    case servers = "Servers"

    init(_ kind: ChatBackendKind) {
        switch kind {
        case .codex, .cli, .hermes, .antigravity, .opencode, .gemini: self = .apps
        case .openAI, .openRouter, .api, .gateway: self = .cloud
        case .compatible, .ollama, .lmStudio, .llamaCpp: self = .servers
        }
    }
}

struct ConnectionPickerContent: View {
    let selected: ChatBackendKind
    let onSelect: (ChatBackendKind) -> Void

    @State private var installed = Set<ChatBackendKind>()
    @State private var browsing: ChatProviderGroup?
    private let options: [(kind: ChatBackendKind, title: String, detail: String)] = [
        (.openAI, "OpenAI API", "Direct OpenAI key"),
        (.openRouter, "OpenRouter", "Hosted models via OpenRouter"),
        (.compatible, "Custom OpenAI-compatible", "Your own server and model ID"),
        (.ollama, "Ollama", "Local models · port 11434"),
        (.lmStudio, "LM Studio", "Local models · port 1234"),
        (.llamaCpp, "llama.cpp", "Local llama-server · port 8080"),
        (.api, "Anthropic API", "Direct Anthropic key with inline previews"),
        (.gateway, "Vercel AI Gateway", "One key for Anthropic, OpenAI, Google, DeepSeek, Qwen…"),
        (.codex, "Codex CLI", "Local OpenAI Codex CLI (codex exec) and its login"),
        (.hermes, "Hermes CLI", "Local Hermes Agent (hermes acp) and its providers"),
        (.antigravity, "Antigravity", "agy acp --stdio"),
        (.opencode, "OpenCode", "opencode acp"),
        (.gemini, "Gemini CLI", "gemini --acp"),
        (.cli, "Claude CLI", "Local Claude Code CLI (claude, experimental)"),
    ]

    var body: some View {
        let selection = Binding(get: { browsing ?? ChatProviderGroup(selected) }, set: { browsing = $0 })
        let group = selection.wrappedValue
        VStack(alignment: .leading, spacing: 8) {
            AnimatedTabs(options: ChatProviderGroup.allCases, selection: selection, fill: true) { $0.rawValue }
            ForEach(options.filter { ChatProviderGroup($0.kind) == group }, id: \.kind) { option in
                OptionRow(
                    title: option.title,
                    detail: installed.contains(option.kind) ? "Detected on this Mac" : option.detail,
                    on: option.kind == selected
                ) { onSelect(option.kind) }
                .help(option.detail)
            }
        }
        .task {
            let checks = ChatSettings.cliChecks
            installed = await Task.detached {
                Set(
                    checks.compactMap { kind, command, custom in
                        CLILocator.locate(name: command, custom: custom) == nil ? nil : kind
                    })
            }.value
        }
    }
}
