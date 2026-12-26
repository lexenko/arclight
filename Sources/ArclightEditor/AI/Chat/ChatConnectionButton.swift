import ArclightCore
import SwiftUI

struct ChatConnectionButton: View {
    let chat: ChatController
    @State private var open = false
    @State private var retry = 0
    @State private var status: Status = .checking

    private enum Status {
        case checking, ready(Int), failed(String)
        var color: Color {
            switch self {
            case .checking: return UI.dim
            case .ready: return UI.success
            case .failed: return UI.danger
            }
        }
        var symbol: String {
            switch self {
            case .checking: return "ellipsis.circle"
            case .ready: return "wrench.and.screwdriver"
            case .failed: return "exclamationmark.triangle.fill"
            }
        }
        var iconColor: Color {
            if case .failed = self { return UI.warning }
            return UI.dim
        }
        var title: String {
            switch self {
            case .checking: return "Checking project tools…"
            case .ready(let count): return "Local server ready · \(count) tools"
            case .failed(let reason): return "Project tools unavailable · \(reason)"
            }
        }
    }

    var body: some View {
        Button {
            withMotion(Motion.snappy) { open.toggle() }
        } label: {
            Image(systemName: status.symbol).font(.system(size: 11, weight: .medium))
                .foregroundStyle(open ? UI.text : status.iconColor)
                .frame(width: 24, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).cursor(.pointingHand)
            .help("Project tools (MCP) · " + status.title)
            .accessibilityLabel("Local project tools")
            .accessibilityValue(status.title)
            .fastPopover(isPresented: $open, align: .trailing) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Project tools").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                    Label(status.title, systemImage: "wrench.and.screwdriver").foregroundStyle(status.color)
                    Hairline()
                    Text(chat.kind.title).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                    Text(providerStatus).fixedSize(horizontal: false, vertical: true)
                    Text("Checking MCP opens the local project without sending a message to your AI provider.")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Check again") { retry += 1 }.buttonStyle(PillButtonStyle(compact: true))
                        Button("AI settings…") {
                            open = false; ChatSettingsLink.open()
                        }.buttonStyle(PillButtonStyle(compact: true))
                    }
                }.font(UI.small).foregroundStyle(UI.label2).popoverChrome(width: 294)
            }
            .task(id: "\(chat.project.path)|\(chat.kind.rawValue)|\(retry)") {
                guard Bundle.main.executableURL?.lastPathComponent == "arclight" else {
                    status = .failed("Open the editor app to check MCP")
                    return
                }
                status = .checking
                let path = chat.project.path
                let args =
                    chat.kind == .codex
                    ? CodexChatBackend.editorArguments(projectPath: path) : ["mcp", "--project", path, "--chat"]
                var environment = ProcessInfo.processInfo.environment
                environment["ARCLIGHT_CONNECTION_CHECK"] = "1"
                let client = MCPStdioClient(
                    transport: ProcessTransport(
                        executable: URL(fileURLWithPath: MCPSetup.executable), arguments: args, environment: environment
                    ))
                defer { client.close() }
                do {
                    let count = try await withThrowingTaskGroup(of: Int.self) { group in
                        group.addTask {
                            try await client.connect(
                                clientName: "arclight-chat-check", version: ArclightVersion.display)
                            guard client.tools.contains(where: { $0.name == "scene_get" }) else {
                                throw MCPClientError.server("Missing scene tools")
                            }
                            return client.tools.count
                        }
                        group.addTask {
                            try await Task.sleep(for: .seconds(8))
                            throw MCPClientError.server("No response after 8 seconds")
                        }
                        defer { group.cancelAll() }
                        return try await group.next() ?? 0
                    }
                    if !Task.isCancelled { status = .ready(count) }
                } catch {
                    if !Task.isCancelled { status = .failed(String(describing: error)) }
                }
            }
    }

    private var providerStatus: String {
        if !chat.hasCredentials { return "Set up this connection in Chat & AI settings." }
        if chat.limitedBackend == chat.kind { return "Usage limit reached. Switch connections or wait for the reset." }
        if chat.running { return chat.activity ?? "Waiting for a response…" }
        guard let turn = chat.transcript.turns.last, turn.backend == chat.kind else {
            return "No reply yet from this connection in this chat."
        }
        if turn.outcome == .failed { return "Last request failed. See the error in chat." }
        if turn.outcome == .stopped { return "Last request stopped." }
        if let id = turn.item, let start = chat.transcript.items.lastIndex(where: { $0.id == id }),
            chat.transcript.items[start...].contains(where: {
                $0.kind == .tool && $0.ok == true && ChatToolNames.origin($0) == .editor
            })
        {
            return "Last reply used Arclight tools."
        }
        return "Last reply received. No successful editor tool call was reported."
    }
}
