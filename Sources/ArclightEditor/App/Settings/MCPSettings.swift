import ArclightCore
import SwiftUI

struct MCPSettings: View {
    let doc: EditorDocument?
    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference(Pref.agentsFeature) private var showAgents = true
    @Preference(Pref.mcpHarness) private var rawHarness = ""

    private var harness: MCPHarness { MCPHarness.resolve(stored: rawHarness.isEmpty ? nil : rawHarness) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Show activity",
                note: "Show connected MCP apps in the editor. Hiding this panel does not stop external apps."
            ) {
                ThemedSwitch(isOn: $showAgents)
            }
            Hairline()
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
                    "Let standalone coding agents (Claude Code, Codex, Hermes, Cursor, VS Code…) read and edit Arclight projects via MCP."
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    MCPHarnessPicker().frame(maxWidth: 260)
                    CodeBox(text: harness.snippet())
                    Text(harness.hint).font(UI.small).foregroundStyle(UI.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    CopyButton(
                        title: harness.copyTitle, value: { harness.snippet() }, symbol: harness.symbol,
                        primary: true)
                    if let doc {
                        SmallCapsLabel("This project").padding(.top, 6)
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
