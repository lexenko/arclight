import ArclightCore
import SwiftUI

struct ChatSettingsView: View {
    @State private var backend = ChatSettings.backend
    @State private var model = ChatSettings.model
    @State private var effort = ChatSettings.effort
    @State private var stages = Set(ChatSettings.directionStages)
    @State private var web = ChatSettings.webSearch
    @State private var hermesPath = ChatSettings.hermesPath
    @State private var hermesModel = ChatSettings.hermesModel
    @State private var hermesCatalog = HermesModelCatalog.Snapshot()
    @State private var hermesFound: String?
    @State private var checkingHermes = false
    @State private var cliPath = ChatSettings.cliPath
    @State private var cliFound: String?
    @State private var checkingCLI = false
    @State private var modelPopover = false

    private let connectionLabels = ["Anthropic API", "Hermes CLI", "Claude CLI"]

    private func connectionLabel(_ k: ChatBackendKind) -> String {
        switch k {
        case .api: return "Anthropic API"
        case .hermes: return "Hermes CLI"
        case .cli: return "Claude CLI"
        }
    }

    private func connectionKind(_ label: String) -> ChatBackendKind {
        switch label {
        case "Hermes CLI": return .hermes
        case "Claude CLI": return .cli
        default: return .api
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Connection").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
                SegmentedChoice(value: connectionLabel(backend), options: connectionLabels) { label in
                    let v = connectionKind(label)
                    backend = v
                    ChatSettings.backend = v
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                    if v == .hermes { detectHermes() }
                    if v == .cli { detectCLI() }
                }
                .frame(maxWidth: 320)
            }
            if backend == .hermes {
                Text(
                    "Uses your local Hermes Agent CLI (hermes acp) with its configured provider, model, and credentials (for example Alibaba Token Plan)."
                )
                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                CLIDetectRow(
                    placeholder: "Path (empty: find hermes automatically)",
                    notFound: "Not found — install Hermes or set its path",
                    path: $hermesPath,
                    found: hermesFound,
                    checking: checkingHermes
                ) {
                    ChatSettings.hermesPath = hermesPath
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
                            ChatSettings.hermesModel = id
                            hermesModel = id
                            NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                            modelPopover = false
                        }
                        .popoverChrome(width: 320)
                    }
                }
            } else {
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
            HStack(alignment: .center, spacing: 8) {
                Text("Effort").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
                EffortSlider(selected: effort) { v in
                    effort = v; ChatSettings.effort = v;
                    NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                }
                .frame(width: 240)
            }
            Text("Higher effort thinks longer: better on big changes, slower and costlier on small ones.")
                .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                Text("Ask first").font(UI.small).foregroundStyle(UI.label2).frame(width: 68, alignment: .leading)
                HStack(spacing: 6) {
                    ForEach(ChatChoice.Stage.direction, id: \.self) { st in
                        ChipToggle(title: st.label, isOn: binding(st))
                    }
                }
            }
            .padding(.top, 2)
            Text(
                "Before building a new scene, the AI checks these with you in the chat: a short brief, a few style frames to pick from, a storyboard of still beats, and how things move. Turn all off to build straight away, or say “just build it”."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            if backend == .api {
                HStack(spacing: 8) {
                    ThemedSwitch(
                        isOn: Binding(
                            get: { web },
                            set: { v in
                                web = v; ChatSettings.webSearch = v;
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
        .onAppear {
            if backend == .hermes { detectHermes() }
            if backend == .cli { detectCLI() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            backend = ChatSettings.backend; model = ChatSettings.model
            hermesModel = ChatSettings.hermesModel; effort = ChatSettings.effort
        }
    }

    private var currentHermesModelLabel: String {
        if hermesModel.isEmpty {
            return hermesCatalog.current.map { "Hermes default (\(HermesModelOption.shortId($0)))" }
                ?? "Hermes default"
        }
        return hermesCatalog.models.first(where: { $0.id == hermesModel })?.name ?? hermesModel
    }

    private func detectHermes(force: Bool = false) {
        checkingHermes = true
        let custom = hermesPath
        Task.detached {
            let exe = CLILocator.locateHermes(custom: custom)
            let text = exe.map { e in "\(e.path)" + (CLILocator.hermesVersion(e).map { " · \($0)" } ?? "") }
            let snap: HermesModelCatalog.Snapshot
            if let exe {
                snap = await HermesModelCatalog.fetch(executable: exe, force: force)
            } else {
                snap = HermesModelCatalog.Snapshot()
            }
            await MainActor.run {
                hermesFound = text
                hermesCatalog = snap
                checkingHermes = false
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
