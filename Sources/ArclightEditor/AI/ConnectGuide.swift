import AppKit
import ArclightCore
import SwiftUI

enum MCPHarness: String, CaseIterable, Identifiable, Sendable {
    case antigravity, opencode, gemini, windsurf, zed, claudeCode, codexCLI, hermes, cursor, vsCode, claudeDesktop,
        codexToml, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .antigravity: return "Antigravity CLI"
        case .opencode: return "OpenCode"
        case .gemini: return "Gemini CLI"
        case .windsurf: return "Windsurf"
        case .zed: return "Zed"
        case .claudeCode: return "Claude Code"
        case .codexCLI: return "Codex CLI"
        case .hermes: return "Hermes Agent"
        case .cursor: return "Cursor"
        case .vsCode: return "VS Code"
        case .claudeDesktop: return "Claude Desktop"
        case .codexToml: return "Codex (config.toml)"
        case .other: return "Other MCP client"
        }
    }

    var detail: String {
        switch self {
        case .antigravity, .gemini: return "Terminal command"
        case .opencode: return "JSON · opencode.json"
        case .zed: return "JSON · settings.json"
        case .windsurf: return "JSON · mcp_config.json"
        case .claudeCode: return "Terminal command · ~/.claude.json"
        case .codexCLI: return "Terminal command · ~/.codex/config.toml"
        case .hermes: return "Terminal command · ~/.hermes/config.yaml"
        case .cursor: return "JSON · ~/.cursor/mcp.json"
        case .vsCode: return "JSON · .vscode/mcp.json"
        case .claudeDesktop: return "JSON · claude_desktop_config.json"
        case .codexToml: return "TOML · ~/.codex/config.toml"
        case .other: return "Standard stdio mcpServers JSON"
        }
    }

    var hint: String {
        switch self {
        case .antigravity, .gemini: return "Run in Terminal and restart the CLI."
        case .opencode, .zed, .windsurf: return "Merge into your MCP settings (\(detail))."
        case .claudeCode: return "Run in Terminal, then start a new Claude Code session."
        case .codexCLI: return "Run in Terminal, then start a new Codex session."
        case .hermes: return "Run in Terminal, then restart Hermes Agent."
        case .cursor: return "Add to ~/.cursor/mcp.json (or .cursor/mcp.json in a workspace)."
        case .vsCode: return "Add to .vscode/mcp.json (or user settings mcp.json)."
        case .claudeDesktop: return "Add to ~/Library/Application Support/Claude/claude_desktop_config.json."
        case .codexToml: return "Add to ~/.codex/config.toml."
        case .other: return "Add to your client's MCP stdio configuration."
        }
    }

    var isCommand: Bool {
        switch self {
        case .antigravity, .gemini, .claudeCode, .codexCLI, .hermes: return true
        case .opencode, .windsurf, .zed, .cursor, .vsCode, .claudeDesktop, .codexToml, .other: return false
        }
    }

    var symbol: String { isCommand ? "terminal" : (self == .codexToml ? "doc.text" : "curlybraces") }
    var copyTitle: String { isCommand ? "Copy command" : "Copy config" }

    func snippet(executable: String = MCPSetup.executable) -> String {
        let sh = Self.escapeShellDoubleQuoted(executable)
        let esc = Self.escapeStringLiteral(executable)
        switch self {
        case .claudeCode:
            return "claude mcp add -s user arclight -- \"\(sh)\" mcp"
        case .codexCLI:
            return "codex mcp add arclight -- \"\(sh)\" mcp"
        case .hermes:
            return "hermes mcp add arclight -- \"\(sh)\" mcp"
        case .antigravity: return "agy mcp add arclight -- \"\(sh)\" mcp"
        case .gemini: return "gemini mcp add -s user arclight \"\(sh)\" mcp"
        case .zed: return #"{"context_servers":{"arclight":{"command":"\#(esc)","args":["mcp"]}}}"#
        case .opencode: return #"{"mcp":{"servers":{"arclight":{"type":"local","command":["\#(esc)","mcp"]}}}}"#
        case .windsurf, .cursor, .claudeDesktop, .other:
            return """
                {
                  "mcpServers": {
                    "arclight": {
                      "command": "\(esc)",
                      "args": ["mcp"]
                    }
                  }
                }
                """
        case .vsCode:
            return """
                {
                  "servers": {
                    "arclight": {
                      "type": "stdio",
                      "command": "\(esc)",
                      "args": ["mcp"]
                    }
                  }
                }
                """
        case .codexToml:
            return """
                [mcp_servers.arclight]
                command = "\(esc)"
                args = ["mcp"]
                """
        }
    }

    static func defaultFor(backend: ChatBackendKind) -> MCPHarness {
        switch backend {
        case .antigravity: return .antigravity
        case .gemini: return .gemini
        case .opencode: return .opencode
        case .codex: return .codexCLI
        case .hermes: return .hermes
        case .openAI, .openRouter, .ollama, .lmStudio, .llamaCpp, .compatible, .api, .gateway, .cli: return .claudeCode
        }
    }

    static func resolve(stored: String?, backend: ChatBackendKind = ChatSettings.backend) -> MCPHarness {
        stored.flatMap(MCPHarness.init(rawValue:)) ?? defaultFor(backend: backend)
    }

    private static func escapeShellDoubleQuoted(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }

    private static func escapeStringLiteral(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

enum MCPSetup {
    static var executable: String { Bundle.main.executablePath ?? "/path/to/arclight" }

    static var claudeCodeCommand: String { MCPHarness.claudeCode.snippet() }

    static var configJSON: String { MCPHarness.other.snippet() }

    static func filmPrompt(projectPath: String?) -> String {
        let project = projectPath.map { " Open the Arclight project \(String(reflecting: $0))." } ?? ""
        return """
            Use Arclight from the start of this film.\(project) Before writing or handing off the script, call Arclight’s guide with topic "story,world". Keep my approved choices. Tell me the opening idea and the moment you’ll test. Plan picture and sound together, respecting any request for silence. Carry that plan into the editable cut.

            My brief

            """
    }

    static func copy(_ s: String) { NSPasteboard.general.copyText(s) }
}

struct MCPHarnessPicker: View {
    @Preference(Pref.mcpHarness) private var raw = ""
    @State private var open = false

    private var current: MCPHarness { MCPHarness.resolve(stored: raw.isEmpty ? nil : raw) }

    var body: some View {
        FieldButton(spacing: 6) {
            open.toggle()
        } label: {
            Image(systemName: current.symbol).font(.system(size: 10.5, weight: .medium)).foregroundStyle(UI.dim)
            Text(current.title).font(UI.font).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
        }
        .fastPopover(isPresented: $open, edge: .bottom, align: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach([true, false], id: \.self) { command in
                    PopoverMenuSection(command ? "Terminal command" : "Configuration file")
                    ForEach(MCPHarness.allCases.filter { $0.isCommand == command }) { harness in
                        PopoverMenuRow(title: harness.title, checked: harness == current) {
                            raw = harness.rawValue
                            open = false
                        }
                        .help(harness.detail)
                        .accessibilityHint(harness.detail)
                    }
                }
            }
            .padding(6)
            .frame(width: 260)
        }
    }
}

struct CopyButton: View {
    let title: String
    let value: () -> String
    var symbol = "doc.on.doc"
    var help = ""
    var primary = false
    @State private var copied = false
    @State private var token = 0

    var body: some View {
        Button {
            MCPSetup.copy(value())
            token += 1
            let current = token
            withMotion(Motion.snappy) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                guard token == current else { return }
                withMotion(UI.fade) { copied = false }
            }
        } label: {
            HStack(spacing: 5) {
                if copied && !primary {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(UI.success)
                } else {
                    Image(systemName: copied ? "checkmark" : symbol)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(copied ? "Copied" : title).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
        }
        .buttonStyle(HoverButtonStyle(name: "copy \(title)", on: primary, padding: 9, height: 24, cornerRadius: 6))
        .help(copied ? "Copied!" : help)
    }
}

struct CodeBox: View {
    let text: String
    var body: some View {
        Text(verbatim: text).font(UI.monoSmall).foregroundStyle(UI.text).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true).padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.field))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(UI.fieldBorder))
    }
}

struct ConnectGuide: View {
    let projectPath: String?
    var showPath = false
    @Preference(Pref.mcpHarness) private var rawHarness = ""

    private var harness: MCPHarness { MCPHarness.resolve(stored: rawHarness.isEmpty ? nil : rawHarness) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, "Add Arclight to your agent (once)") {
                MCPHarnessPicker()
                CodeBox(text: harness.snippet())
                Text(harness.hint).font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                CopyButton(
                    title: harness.copyTitle, value: { harness.snippet() }, symbol: harness.symbol,
                    help: harness.hint, primary: true)
            }
            step(2, projectPath == nil ? "Start a film in your agent" : "Start a chat in your agent") {
                if showPath, let projectPath {
                    Text(URL(fileURLWithPath: projectPath).tildePath)
                        .font(UI.monoSmall).foregroundStyle(UI.label2)
                        .lineLimit(1).truncationMode(.middle).help(projectPath)
                }
                HStack(spacing: 6) {
                    if let projectPath {
                        CopyButton(
                            title: "Copy project path", value: { projectPath }, symbol: "folder",
                            help: "Paste this path into your agent to open this project.")
                    }
                    CopyButton(
                        title: "Copy film prompt", value: { MCPSetup.filmPrompt(projectPath: projectPath) },
                        symbol: "film",
                        help: "Paste into a fresh chat and add your brief. Starts with story, picture and sound."
                            + (projectPath == nil ? "" : " Includes this project path."))
                }
            }
        }
    }

    private func step<C: View>(_ n: Int, _ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n)").font(.system(size: 10, weight: .bold)).foregroundStyle(UI.ai)
                .frame(width: 18, height: 18).background(Circle().fill(UI.ai.opacity(0.15)))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                content()
            }
        }
    }
}
