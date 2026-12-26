import ArclightCore
import SwiftUI

struct MCPSettings: View {
    let doc: EditorDocument?
    @ObservedObject private var monitor = AgentMonitor.shared
    @Preference(Pref.agentsFeature) private var showAgents = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !monitor.agents.isEmpty {
                SettingRow(label: "Connected") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(monitor.agents) { AgentRow(agent: $0, project: doc?.url) }
                    }
                    .animation(Motion.snappy, value: monitor.agents.map(\.pid))
                }
                Hairline()
            }
            SettingRow(
                label: monitor.agents.isEmpty ? "Connect an agent" : "Connect another agent",
                note: "Let an external app read and edit Arclight projects via MCP."
            ) {
                ConnectGuide(projectPath: doc?.url.path, showPath: true)
            }
            Hairline()
            SettingRow(label: "Show activity") {
                HStack(spacing: 8) {
                    ThemedSwitch(isOn: $showAgents)
                    Text("External agents can still run when Activity is hidden.")
                        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
