import ArclightCore
import SwiftUI

struct MCPSettings: View {
    let doc: EditorDocument?
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Connected",
                note: "External AI agents connected to Arclight right now. Each agent session runs its own MCP server."
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    if monitor.agents.isEmpty {
                        HStack(spacing: 7) {
                            StatusDot(color: UI.faint)
                            Text("No AI agent connected").font(UI.font).foregroundStyle(UI.label2)
                        }
                        .padding(.top, 2)
                    }
                    ForEach(monitor.agents) { AgentRow(agent: $0, project: doc?.url) }
                }
                .animation(Motion.snappy, value: monitor.agents.map(\.pid))
            }
            Hairline()
            SettingRow(
                label: "Connect an agent",
                note:
                    "Let standalone coding agents (Claude Code, Cursor, Codex, VS Code…) read and edit Arclight projects via MCP."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    SmallCapsLabel("Claude Code")
                    CodeBox(text: MCPSetup.claudeCodeCommand)
                    CopyButton(
                        title: "Copy command", value: { MCPSetup.claudeCodeCommand }, symbol: "terminal",
                        primary: true)
                    SmallCapsLabel("Other MCP clients (Cursor, Codex, VS Code…)").padding(.top, 4)
                    CodeBox(text: MCPSetup.configJSON)
                    CopyButton(title: "Copy config", value: { MCPSetup.configJSON }, symbol: "curlybraces")
                    if let doc {
                        SmallCapsLabel("This project").padding(.top, 4)
                        HStack(spacing: 8) {
                            Text(doc.url.tildePath).font(UI.monoSmall).foregroundStyle(UI.label2)
                                .lineLimit(1).truncationMode(.middle)
                            CopyButton(title: "Copy path", value: { doc.url.path }, symbol: "folder")
                        }
                    }
                }
            }
        }
    }
}
