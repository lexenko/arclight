import ArclightCore
import SwiftUI

struct ChatSettingsView: View {
    @Binding var detail: AISettingsDetail?
    @State private var backend = ChatSettings.backend
    @State private var model = ChatSettings.model
    @State private var effort = ChatSettings.effort
    @State private var stages = Set(ChatSettings.hasExplicitDirection ? ChatSettings.directionStages : [])
    @State private var web = ChatSettings.webSearch
    @State private var hermesPath = ChatSettings.acpPath
    @State private var hermesModel = ChatSettings.acpModel
    @State private var hermesCatalog = HermesModelCatalog.Snapshot()
    @State private var hermesFound: String?
    @State private var checkingHermes = false
    @State private var gatewayModel = ChatSettings.gatewayModel
    @State private var gatewayCatalog = VercelGatewayCatalog.cached()
    @State private var loadingGateway = false
    @State private var directorEye = ChatSettings.directorEye
    @State private var independentReview = ChatSettings.independentReview
    @State private var codexPath = ChatSettings.codexPath
    @State private var codexModel = ChatSettings.codexModel
    @State private var codexCatalog = CodexModelCatalog.load()
    @State private var codexFound: String?
    @State private var checkingCodex = false
    @State private var cliPath = ChatSettings.cliPath
    @State private var cliFound: String?
    @State private var checkingCLI = false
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
            AISettingsDisclosure(
                title: "New chats", summary: stages.isEmpty ? "Make it for me" : "Step by step",
                section: .direction, detail: $detail
            ) { directionSection }
            if backend == .codex {
                AISettingsDisclosure(
                    title: "Automatic reviews", summary: reviewSummary, section: .reviews, detail: $detail
                ) { reviewSection }
            }
        }
        .onAppear {
            if backend.acp != nil { detectHermes() }
            if backend == .gateway { loadGatewayModels() }
            if backend == .codex { detectCodex() }
            if backend == .cli { detectCLI() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            let changed = backend != ChatSettings.backend
            backend = ChatSettings.backend
            hermesPath = ChatSettings.acpPath
            if changed && backend.acp != nil { hermesCatalog = .init(); detectHermes() }
            model = ChatSettings.model
            hermesModel = ChatSettings.acpModel
            gatewayModel = ChatSettings.gatewayModel
            codexModel = ChatSettings.codexModel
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
                    if v == .gateway { loadGatewayModels() }
                    if v == .codex { detectCodex() }
                    if v == .cli { detectCLI() }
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
            found: hermesFound,
            checking: checkingHermes
        ) {
            ChatSettings.acpPath = hermesPath
            NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
            detectHermes(force: true)
        }
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(currentHermesModelLabel).font(UI.font).foregroundStyle(UI.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 300)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                HermesModelPickerContent(
                    catalog: hermesCatalog,
                    selected: hermesModel,
                    loading: checkingHermes,
                    onReload: { detectHermes(force: true) }
                ) { id in
                    ChatSettings.acpModel = id
                    hermesModel = id
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    modelPopover = false
                }
                .popoverChrome(width: 320)
            }
        }
    }

    @ViewBuilder
    private var codexSection: some View {
        Text("Uses your local Codex CLI and its ChatGPT or OpenAI login.")
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
        CLIDetectRow(
            placeholder: "Path (empty: find codex automatically)",
            notFound: "Not found — install @openai/codex or set its path",
            path: $codexPath,
            found: codexFound,
            checking: checkingCodex
        ) {
            ChatSettings.codexPath = codexPath
            NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
            detectCodex()
        }
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(currentCodexModelLabel).font(UI.font).foregroundStyle(UI.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 300)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                CodexModelPickerContent(
                    catalog: codexCatalog,
                    selected: codexModel,
                    loading: checkingCodex,
                    onReload: { detectCodex() }
                ) { id in
                    ChatSettings.codexModel = id
                    codexModel = id
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    modelPopover = false
                }
                .popoverChrome(width: 320)
            }
        }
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
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(currentGatewayModelLabel).font(UI.font).foregroundStyle(UI.text)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 300)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                GatewayModelPickerContent(
                    catalog: gatewayCatalog,
                    selected: gatewayModel,
                    loading: loadingGateway,
                    onReload: { loadGatewayModels(force: true) }
                ) { id in
                    ChatSettings.gatewayModel = id
                    gatewayModel = id
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    modelPopover = false
                }
                .popoverChrome(width: 340)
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
                found: cliFound,
                checking: checkingCLI
            ) {
                ChatSettings.cliPath = cliPath
                NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                detectCLI()
            }
        }
        HStack(spacing: 8) {
            Text("Model").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { modelPopover.toggle() }) {
                Text(model.label).font(UI.font).foregroundStyle(UI.text)
            }
            .frame(width: 170)
            .fastPopover(isPresented: $modelPopover, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 4) {
                    AnthropicModelList(selected: model) { m in
                        ChatSettings.model = m
                        model = m
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                }
                .popoverChrome(width: 240)
            }
        }
    }

    private var reviewSummary: String {
        switch (directorEye, independentReview) {
        case (false, false): return "Off"
        case (true, false): return "Director’s Eye"
        case (false, true): return "Independent art review"
        case (true, true): return "Both on"
        }
    }

    @ViewBuilder
    private var reviewSection: some View {
        Label("Reviews and revisions use additional time and account quota.", systemImage: "clock")
            .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
        reviewOption(
            "Director’s Eye",
            isOn: Binding(
                get: { directorEye },
                set: {
                    directorEye = $0; ChatSettings.directorEye = $0
                }
            ),
            note:
                "In Make it for me, Codex checks frames and audio measurements against your request. It can revise a new cut up to twice."
        )
        reviewOption(
            "Independent art review",
            isOn: Binding(
                get: { independentReview },
                set: {
                    independentReview = $0; ChatSettings.independentReview = $0
                }
            ),
            note:
                "A separate Codex session uses your OpenAI login without custom CLI settings. It reads frames before seeing the brief, then checks them against it. Only passing drafts reach the choice card. Corrections stop after three tries or repeated rejections."
        )
    }

    private func reviewOption(_ label: String, isOn: Binding<Bool>, note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ThemedSwitch(isOn: isOn).accessibilityLabel(label)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                Text(note).font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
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

    @ViewBuilder private var directionSection: some View {
        Text("Choose where Arclight pauses for your input.")
            .font(UI.small).foregroundStyle(UI.label2)
        ForEach(ChatChoice.Stage.direction, id: \.self) { st in
            ThemedCheckbox(question(st), isOn: binding(st))
        }
        Text(
            "Leave all off for Make it for me. Selecting any stage starts new chats in Step by step. You can change modes in Chat options."
        )
        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func question(_ stage: ChatChoice.Stage) -> String {
        switch stage {
        case .world: "Pitch 2–3 distinct audiovisual worlds before building"
        case .brief: "Confirm the goal and audience"
        case .look: "Show stills or short motion studies so I can pick a style"
        case .storyboard: "Show the scenes in order before animating"
        case .motion: "Let me choose how fast and smoothly things move"
        case .sound: "Let me choose the sound"
        }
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

    private var currentGatewayModelLabel: String {
        let active = gatewayModel.isEmpty ? ChatSettings.defaultGatewayModel : gatewayModel
        return VercelGatewayCatalog.option(for: active)?.shortName ?? active
    }

    private func loadGatewayModels(force: Bool = false) {
        loadingGateway = true
        let baseURL = KeychainStore.vercelGatewayBaseURL()
        Task.detached {
            let items = await VercelGatewayCatalog.fetch(baseURL: baseURL, force: force)
            await MainActor.run {
                gatewayCatalog = items
                loadingGateway = false
            }
        }
    }

    private var currentHermesModelLabel: String {
        if hermesModel.isEmpty {
            return hermesCatalog.current.map { "\(backend.title) default (\(HermesModelOption.shortId($0)))" }
                ?? "\(backend.title) default"
        }
        return hermesCatalog.models.first(where: { $0.id == hermesModel })?.name ?? hermesModel
    }

    private func detectHermes(force: Bool = false) {
        checkingHermes = true
        guard let provider = backend.acp else { return }
        let custom = hermesPath
        Task.detached {
            let exe = CLILocator.locate(name: provider.command, custom: custom)
            let text = exe.map { e in "\(e.path)" }
            let snap: HermesModelCatalog.Snapshot
            if let exe {
                snap = await HermesModelCatalog.fetch(executable: exe, provider: provider, force: force)
            } else {
                snap = HermesModelCatalog.Snapshot()
            }
            await MainActor.run {
                guard backend.acp == provider else { return }
                hermesFound = text
                hermesCatalog = snap
                checkingHermes = false
            }
        }
    }

    private var currentCodexModelLabel: String {
        if codexModel.isEmpty {
            return codexCatalog.current.map { "Codex default (\($0))" } ?? "Codex default"
        }
        return CodexModelCatalog.displayName(for: codexModel, in: codexCatalog)
    }

    private func detectCodex() {
        checkingCodex = true
        let custom = codexPath
        Task.detached {
            let exe = CLILocator.locateCodex(custom: custom)
            let text = exe.map { e in "\(e.path)" + (CLILocator.codexVersion(e).map { " · \($0)" } ?? "") }
            let snap = CodexModelCatalog.load()
            await MainActor.run {
                codexFound = text
                codexCatalog = snap
                checkingCodex = false
            }
        }
    }

    private func detectCLI() {
        checkingCLI = true
        let custom = cliPath
        Task.detached {
            let exe = CLILocator.locate(custom: custom)
            let text = exe.map { e in "\(e.path)" + (CLILocator.version(e).map { " · \($0)" } ?? "") }
            await MainActor.run {
                cliFound = text
                checkingCLI = false
            }
        }
    }

    private func binding(_ st: ChatChoice.Stage) -> Binding<Bool> {
        Binding(
            get: { stages.contains(st) },
            set: { on in
                if on { stages.insert(st) } else { stages.remove(st) }
                ChatSettings.directionStages = Array(stages)
            })
    }
}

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
