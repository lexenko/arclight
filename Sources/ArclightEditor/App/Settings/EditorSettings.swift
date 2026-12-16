import AppKit
import ArclightCore
import SwiftUI

struct EditorSettings: View {
    let doc: EditorDocument?
    @AppStorage(Pref.snapping) private var snapping = true
    @AppStorage(Pref.theme) private var theme = AppTheme.dark.rawValue
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Theme", note: "Change the editor colors. Use Visual Style for your animation."
            ) {
                AppThemeGrid(
                    selection: Binding(get: { theme }, set: { if let t = AppTheme(rawValue: $0) { AppTheme.apply(t) } })
                )
            }
            Hairline()
            SettingRow(
                label: "Workspace",
                note: "All tools are optional. You can edit and export without AI. Turning off chat stops active chats."
            ) {
                WorkspaceOptions()
            }
            Hairline()
            SettingRow(
                label: "Snapping", note: "Snap drags to the playhead, keyframes and layer edges. Toggle anytime with N."
            ) {
                ThemedSwitch(
                    isOn: Binding(
                        get: { doc?.snapping ?? snapping },
                        set: {
                            snapping = $0; doc?.snapping = $0
                        })
                )
            }
            Hairline()
            SettingRow(
                label: "Panels",
                note:
                    "Restore all sidebars and timeline visibility and sizes, and put the AI panel back at default width."
            ) {
                Button("Reset layout") {
                    for k in [
                        Pref.leftWidth, Pref.rightWidth, Pref.timelineHeight, Pref.aiWidth, Pref.aiFloating,
                        Pref.aiFloat, Pref.leftVisible, Pref.rightVisible, Pref.timelineVisible,
                    ] {
                        Pref.store.removeObject(forKey: k)
                    }
                }.buttonStyle(PillButtonStyle())
            }
        }
    }
}

private struct AppThemeGrid: View {
    @Binding var selection: String
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
            ForEach(AppTheme.allCases) { t in
                let p = t.palette, on = selection == t.rawValue
                Button {
                    selection = t.rawValue
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).fill(p.text).frame(width: 26, height: 4)
                            Spacer()
                            Circle().fill(p.accent).frame(width: 8, height: 8)
                        }
                        RoundedRectangle(cornerRadius: 2).fill(p.dim).frame(width: 40, height: 3)
                        RoundedRectangle(cornerRadius: 3).fill(p.raised).frame(height: 12)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(p.border))
                        Text(t.title).font(.system(size: 11, weight: .medium)).foregroundStyle(p.text)
                            .lineLimit(1).minimumScaleFactor(0.9)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 7).fill(p.panel))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7).stroke(on ? UI.accent : UI.border, lineWidth: on ? 2 : 1)
                    )
                    .hitArea()
                }
                .buttonStyle(.plain).cursor(.pointingHand).help(t.title)
            }
        }
    }
}

struct WorkspaceOptions: View {
    @Preference(Pref.thumbnails) private var thumbnails = false
    @Preference(Pref.chatFeature) private var chat = true
    @Preference(Pref.agentsFeature) private var agents = true
    @Preference(Pref.scriptFeature) private var script = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            option("Built-in chat", "Ask an AI to edit inside Arclight.", $chat)
            option("External agents", "Show activity from MCP apps. They connect separately.", $agents)
            option("Script", "Show narration and include it in chat context.", $script)
            option(Workspace.thumbnail.title, "Try designing covers and still images. Tools may change.", $thumbnails)
        }
    }
    private func option(_ title: String, _ note: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            ThemedSwitch(isOn: value)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(UI.font).foregroundStyle(UI.text)
                Text(note).font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
