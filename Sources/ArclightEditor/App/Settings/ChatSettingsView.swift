import ArclightCore
import SwiftUI

struct ChatSettingsView: View {
    @Binding var detail: AISettingsDetail?
    @State private var models = ChatModelBrowser(inSettings: true)
    private var backend: ChatBackendKind { models.backend }
    @State private var effort = ChatSettings.effort
    @State private var web = ChatSettings.webSearch
    @State private var hermesPath = ChatSettings.acpPath
    @State private var codexPath = ChatSettings.codexPath
    @State private var cliPath = ChatSettings.cliPath
    @State private var modelPopover = false
    @State private var connectionPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            connectionRow
            switch backend {
            case .hermes, .antigravity, .opencode, .gemini: hermesSection
            case .openAI, .openRouter, .ollama, .lmStudio, .llamaCpp, .compatible:
                EndpointSettings(kind: backend).id(backend)
            case .gateway: gatewaySection
            case .codex: codexSection
            case .api, .cli: anthropicSection
            }
            effortRow
            if backend == .api { webSearchSection }
            Hairline()
            ChatReviewSettings(backend: backend, detail: $detail)
        }
        .onAppear { models.refresh(.appear) }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            let previous = backend
            models.refresh(.settingsChanged)
            if backend != previous {
                modelPopover = false
                hermesPath = ChatSettings.acpPath
                codexPath = ChatSettings.codexPath
                cliPath = ChatSettings.cliPath
            }
            effort = ChatSettings.effort
        }
    }

    private var connectionRow: some View {
        HStack(spacing: 8) {
            Text("Provider").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { connectionPopover.toggle() }) {
                Text(backend.title).font(UI.font).foregroundStyle(UI.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 300)
            .fastPopover(isPresented: $connectionPopover, edge: .bottom, align: .leading) {
                ConnectionPickerContent(selected: backend) { v in
                    ChatSettings.backend = v
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    connectionPopover = false
                    models.refresh(.appear)
                }
                .popoverChrome(width: 340)
            }
        }
    }

    @ViewBuilder
    private var hermesSection: some View {
        Text(
            "Uses your local \(backend.title) with its configured provider, model and login."
        )
        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
        CLIDetectRow(
            placeholder: "Path (empty: detect automatically)",
            notFound: "Not found — install \(backend.title) or set its path",
            path: $hermesPath,
            found: models.catalog.found,
            checking: models.loading
        ) {
            ChatSettings.acpPath = hermesPath
            models.refresh(.reload)
            NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
        }
        modelRow(width: 320)
    }

    @ViewBuilder
    private var codexSection: some View {
        Text("Uses your local Codex CLI and its ChatGPT or OpenAI login.")
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
        CLIDetectRow(
            placeholder: "Path (empty: find codex automatically)",
            notFound: "Not found — install @openai/codex or set its path",
            path: $codexPath,
            found: models.catalog.found,
            checking: models.loading
        ) {
            ChatSettings.codexPath = codexPath
            models.refresh(.reload)
            NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
        }
        modelRow(width: 320)
    }

    @ViewBuilder
    private var gatewaySection: some View {
        Text(
            "Routes the built-in chat through Vercel AI Gateway (https://ai-gateway.vercel.sh) using one key across Anthropic, OpenAI, Google, DeepSeek and Qwen with direct image previews."
        )
        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
        APIKeyField(
            name: "Vercel AI Gateway key",
            read: { KeychainStore.vercelGatewayKey() },
            write: KeychainStore.setVercelGatewayKey,
            ready: "Ready — open the AI panel (⌥⌘A) ▸ Chat",
            missing: "No key — create one in Vercel AI Gateway",
            link: ("Open Vercel", URL(string: "https://vercel.com/d?to=%2F%5Bteam%5D%2F%7E%2Fai%2Fapi-keys")!),
            changed: { NotificationCenter.default.post(name: .chatSettingsChanged, object: nil) })
        modelRow(width: 340)
    }

    private func modelRow(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(models.displayName).font(UI.font).foregroundStyle(UI.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 300)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                ChatProviderPicker(models: models) { modelPopover = false }
                    .popoverChrome(width: width)
            }
        }
    }

    @ViewBuilder
    private var anthropicSection: some View {
        if backend == .api {
            APIKeyField(
                name: "Anthropic API key", read: { KeychainStore.chatKey() }, write: KeychainStore.setChatKey,
                ready: "Ready — open the AI panel (⌥⌘A) ▸ Chat",
                missing: "No key — create one in the Anthropic Console",
                link: ("Open Console", URL(string: "https://console.anthropic.com/settings/keys")!),
                changed: { NotificationCenter.default.post(name: .chatSettingsChanged, object: nil) })
        } else {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11))
                    .foregroundStyle(UI.warning)
                Text(
                    "Risky / unsupported by provider: runs through your local Claude Code CLI and its login (subscription or key). Provider terms may not allow consumer subscriptions via third-party apps, and behavior can break across CLI updates."
                )
                .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 6).fill(UI.warning.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(UI.warning.opacity(0.28), lineWidth: 1))
            CLIDetectRow(
                placeholder: "Path (empty: find claude automatically)",
                notFound: "Not found — install Claude Code or set its path",
                path: $cliPath,
                found: models.catalog.found,
                checking: models.loading
            ) {
                ChatSettings.cliPath = cliPath
                models.refresh(.reload)
                NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
            }
        }
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(models.displayName).font(UI.font).foregroundStyle(UI.text)
            }
            .frame(width: 170)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 4) {
                    ChatProviderPicker(models: models) { modelPopover = false }
                }
                .popoverChrome(width: 240)
            }
        }
    }

    private var effortRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Effort").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            EffortSlider(selected: effort) { v in
                effort = v
                ChatSettings.effort = v
                NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
            }
            .frame(width: 240)
        }
        .help("Higher effort can help with large changes. It takes more time and can cost more.")
    }

    @ViewBuilder
    private var webSearchSection: some View {
        HStack(spacing: 8) {
            ThemedSwitch(
                isOn: Binding(
                    get: { web },
                    set: { v in
                        web = v
                        ChatSettings.webSearch = v
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    }
                ))
            Text("Let the AI search the web").font(UI.small).foregroundStyle(UI.text)
        }
        .padding(.top, 2)
        Text(
            "For references, facts and finding free assets. About 1 cent per search (billed by Anthropic with the chat); up to 5 searches per reply."
        )
        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
    }
}
