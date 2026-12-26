import ArclightCore
import SwiftUI

struct ChatBrainMenu: View {
    @State private var backend = ChatSettings.backend
    @State private var endpoint = ChatSettings.endpoint(ChatSettings.backend)
    @State private var model = ChatSettings.model
    @State private var hermesModel = ChatSettings.acpModel
    @State private var hermesPath = ChatSettings.acpPath
    @State private var hermesCatalog = HermesModelCatalog.Snapshot()
    @State private var loadingHermes = false
    @State private var gatewayModel = ChatSettings.gatewayModel
    @State private var gatewayCatalog = VercelGatewayCatalog.cached()
    @State private var loadingGateway = false
    @State private var codexModel = ChatSettings.codexModel
    @State private var codexCatalog = CodexModelCatalog.load()
    @State private var modelPopover = false
    @State private var effort = ChatSettings.effort
    @State private var effortPopover = false

    private var modelDisplayName: String {
        if backend.acp != nil {
            let active = hermesModel.isEmpty ? hermesCatalog.current : hermesModel
            return active.map(HermesModelOption.shortId) ?? backend.title
        }
        if backend == .codex {
            let active = codexModel.isEmpty ? (codexCatalog.current ?? "") : codexModel
            return active.isEmpty ? "Codex" : CodexModelCatalog.displayName(for: active, in: codexCatalog)
        }
        if backend == .gateway {
            let active = gatewayModel.isEmpty ? ChatSettings.defaultGatewayModel : gatewayModel
            return gatewayCatalog.first(where: { $0.id == active })?.shortName ?? GatewayModelOption.shortId(active)
        }
        if let endpoint { return endpoint.model.isEmpty ? backend.title : endpoint.model }
        return model.label
    }

    var body: some View {
        // The floating panel can be as narrow as 280 pt. Queue and Stop
        // share this row, so size the labels from the space actually left.
        GeometryReader { space in
            let width = space.size.width
            let compact = endpoint == nil && width < 144
            let effortWidth: CGFloat = effort == .medium ? 70 : 50
            let modelWidth: CGFloat = compact ? 48 : 104
            HStack(spacing: 2) {
                modelButton(compact: compact)
                if endpoint == nil {
                    effortButton(compact: width < modelWidth + effortWidth).fixedSize()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 24)
        .onAppear {
            if backend.acp != nil { loadHermesModels() }
            if backend == .codex { codexCatalog = CodexModelCatalog.load() }
            if backend == .gateway { loadGatewayModels() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            let backendChanged = backend != ChatSettings.backend || hermesPath != ChatSettings.acpPath
            if backendChanged { hermesCatalog = .init() }
            backend = ChatSettings.backend
            endpoint = ChatSettings.endpoint(backend)
            model = ChatSettings.model
            hermesModel = ChatSettings.acpModel
            hermesPath = ChatSettings.acpPath
            gatewayModel = ChatSettings.gatewayModel
            codexModel = ChatSettings.codexModel
            effort = ChatSettings.effort
            if backend.acp != nil, backendChanged || hermesCatalog.models.isEmpty { loadHermesModels() }
            if backend == .codex { codexCatalog = CodexModelCatalog.load() }
            if backend == .gateway, backendChanged || gatewayCatalog.count <= VercelGatewayCatalog.fallbackModels.count
            {
                loadGatewayModels()
            }
        }
    }

    private func modelButton(compact: Bool) -> some View {
        HeaderChip(active: modelPopover, action: { modelPopover.toggle() }) {
            HStack(spacing: 4) {
                if compact {
                    Text("Model").font(UI.small)
                } else {
                    Text(modelDisplayName).font(UI.small.weight(.medium)).lineLimit(1)
                        .minimumScaleFactor(0.92).truncationMode(.middle)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        .foregroundStyle(UI.faint)
                        .rotationEffect(.degrees(modelPopover ? 180 : 0))
                }
            }
        }
        .help(modelHelpText)
        .accessibilityLabel("Chat model")
        .accessibilityValue(modelDisplayName)
        .fastPopover(isPresented: $modelPopover, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                HarnessMenu(selected: backend)
                Divider()
                switch backend {
                case .hermes, .antigravity, .opencode, .gemini:
                    HermesModelPickerContent(
                        catalog: hermesCatalog, selected: hermesModel, loading: loadingHermes,
                        showAISettingsLink: true, onReload: { loadHermesModels(force: true) }
                    ) { id in
                        ChatSettings.acpModel = id; hermesModel = id
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                    .onAppear { loadHermesModels() }
                case .codex:
                    CodexModelPickerContent(
                        catalog: codexCatalog, selected: codexModel, showAISettingsLink: true,
                        onReload: { codexCatalog = CodexModelCatalog.load() }
                    ) { id in
                        ChatSettings.codexModel = id; codexModel = id
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                    .onAppear { codexCatalog = CodexModelCatalog.load() }
                case .openAI, .openRouter, .ollama, .lmStudio, .llamaCpp, .compatible:
                    EndpointSettings(kind: backend, compact: true).id(backend)
                case .gateway:
                    GatewayModelPickerContent(
                        catalog: gatewayCatalog, selected: gatewayModel, loading: loadingGateway,
                        showAISettingsLink: true, onReload: { loadGatewayModels(force: true) }
                    ) { id in
                        ChatSettings.gatewayModel = id; gatewayModel = id
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                    .onAppear { loadGatewayModels() }
                case .api, .cli:
                    AnthropicModelList(selected: model) { m in
                        ChatSettings.model = m; model = m
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                }
            }
            .popoverChrome(
                width: (backend.acp != nil || backend == .codex)
                    ? 310 : (backend == .gateway || endpoint != nil) ? 340 : 250)
        }
    }

    private var modelHelpText: String {
        switch backend {
        case .hermes, .antigravity, .opencode, .gemini: return "Chat model: \(modelDisplayName) (\(backend.title))"
        case .codex: return "Chat model: \(modelDisplayName) (Codex CLI)"
        case .openAI, .openRouter, .ollama, .lmStudio, .llamaCpp, .compatible:
            return "Chat model: \(modelDisplayName) (\(backend.title))"
        case .gateway: return "Chat model: \(modelDisplayName) (Vercel AI Gateway)"
        case .api, .cli: return "Chat model: \(modelDisplayName)"
        }
    }

    private func effortButton(compact: Bool) -> some View {
        HeaderChip(active: effortPopover, action: { effortPopover.toggle() }) {
            HStack(spacing: 3) {
                if compact {
                    Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 11))
                } else {
                    Text(effort.label).font(UI.small).foregroundStyle(UI.dim)
                }
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(UI.faint)
                    .rotationEffect(.degrees(effortPopover ? 180 : 0))
            }
        }
        .help("Thinking effort: \(effort.label)")
        .accessibilityLabel("Thinking effort")
        .accessibilityValue(effort.label)
        .fastPopover(isPresented: $effortPopover, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 6) {
                SmallCapsLabel("Thinking effort")
                EffortSlider(selected: effort) { e in
                    effort = e
                    ChatSettings.effort = e
                }
            }
            .popoverChrome(width: 244)
            .onDisappear { NotificationCenter.default.post(name: .chatSettingsChanged, object: nil) }
        }
    }

    private func loadGatewayModels(force: Bool = false) {
        let baseURL = KeychainStore.vercelGatewayBaseURL()
        Task.detached {
            await MainActor.run { loadingGateway = true }
            let items = await VercelGatewayCatalog.fetch(baseURL: baseURL, force: force)
            await MainActor.run {
                gatewayCatalog = items
                loadingGateway = false
            }
        }
    }

    private func loadHermesModels(force: Bool = false) {
        guard let provider = backend.acp else { return }
        let custom = ChatSettings.acpPath
        Task.detached {
            guard let exe = CLILocator.locate(name: provider.command, custom: custom) else { return }
            if !force, let cached = HermesModelCatalog.cached(for: exe) {
                await MainActor.run { hermesCatalog = cached }
                return
            }
            await MainActor.run { loadingHermes = true }
            let snap = await HermesModelCatalog.fetch(executable: exe, provider: provider, force: force)
            await MainActor.run {
                guard backend.acp == provider else { return }
                hermesCatalog = snap
                loadingHermes = false
            }
        }
    }
}

struct HarnessMenu: View {
    let selected: ChatBackendKind
    @State private var show = false

    var body: some View {
        Button {
            show.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.2.circlepath")
                Text(selected.title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8))
            }
        }.buttonStyle(PillButtonStyle(compact: true)).help("Switch chat connection")
            .fastPopover(isPresented: $show, edge: .top, align: .leading) {
                ConnectionPickerContent(selected: selected) { kind in
                    ChatSettings.backend = kind
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    show = false
                }.popoverChrome(width: 340)
            }
    }
}
