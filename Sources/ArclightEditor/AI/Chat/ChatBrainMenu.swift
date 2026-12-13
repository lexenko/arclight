import ArclightCore
import SwiftUI

struct ChatBrainMenu: View {
    @State private var backend = ChatSettings.backend
    @State private var model = ChatSettings.model
    @State private var hermesModel = ChatSettings.hermesModel
    @State private var hermesPath = ChatSettings.hermesPath
    @State private var hermesCatalog = HermesModelCatalog.Snapshot()
    @State private var loadingHermes = false
    @State private var modelPopover = false
    @State private var effort = ChatSettings.effort
    @State private var effortPopover = false

    private var modelDisplayName: String {
        if backend == .hermes {
            let active = hermesModel.isEmpty ? hermesCatalog.current : hermesModel
            return active.map(HermesModelOption.shortId) ?? "Hermes"
        }
        return model.label
    }

    var body: some View {
        HStack(spacing: 2) {
            modelButton
                .layoutPriority(1)
            effortButton
                .fixedSize()
                .layoutPriority(2)
        }
        .onAppear { if backend == .hermes { loadHermesModels() } }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            let backendChanged = backend != ChatSettings.backend || hermesPath != ChatSettings.hermesPath
            backend = ChatSettings.backend
            model = ChatSettings.model
            hermesModel = ChatSettings.hermesModel
            hermesPath = ChatSettings.hermesPath
            effort = ChatSettings.effort
            if backend == .hermes, backendChanged || hermesCatalog.models.isEmpty { loadHermesModels() }
        }
    }

    private var modelButton: some View {
        HeaderChip(active: modelPopover, action: { modelPopover.toggle() }) {
            HStack(spacing: 4) {
                if backend == .cli || backend == .hermes {
                    Image(systemName: "terminal").font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(UI.dim)
                }
                Text(modelDisplayName).font(.system(size: 11.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(UI.faint)
                    .rotationEffect(.degrees(modelPopover ? 180 : 0))
            }
            .frame(maxWidth: 145, alignment: .leading)
        }
        .frame(minWidth: 52, alignment: .leading)
        .help(backend == .hermes ? "Chat model: \(modelDisplayName) (Hermes)" : "Chat model: \(modelDisplayName)")
        .fastPopover(isPresented: $modelPopover, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                if backend == .hermes {
                    HermesModelPickerContent(
                        catalog: hermesCatalog, selected: hermesModel, loading: loadingHermes,
                        showAISettingsLink: true, onReload: { loadHermesModels(force: true) }
                    ) { id in
                        ChatSettings.hermesModel = id; hermesModel = id
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                    .onAppear { loadHermesModels() }
                } else {
                    AnthropicModelList(selected: model) { m in
                        ChatSettings.model = m; model = m
                        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
                        modelPopover = false
                    }
                }
            }
            .popoverChrome(width: backend == .hermes ? 310 : 250)
        }
    }

    private var effortButton: some View {
        HeaderChip(active: effortPopover, action: { effortPopover.toggle() }) {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(UI.dim)
                Text(effort.label).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(UI.faint)
                    .rotationEffect(.degrees(effortPopover ? 180 : 0))
            }
        }
        .help("Thinking effort: \(effort.label)")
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

    private func loadHermesModels(force: Bool = false) {
        let custom = ChatSettings.hermesPath
        Task.detached {
            guard let exe = CLILocator.locateHermes(custom: custom) else { return }
            if !force, let cached = HermesModelCatalog.cached(for: exe) {
                await MainActor.run { hermesCatalog = cached }
                return
            }
            await MainActor.run { loadingHermes = true }
            let snap = await HermesModelCatalog.fetch(executable: exe, force: force)
            await MainActor.run {
                hermesCatalog = snap
                loadingHermes = false
            }
        }
    }
}
