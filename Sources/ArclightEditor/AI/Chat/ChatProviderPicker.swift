import ArclightCore
import SwiftUI

/// The Chat menu and Settings write the same provider preference and send
/// the same notification. Ignore selections from a superseded popover.
struct ChatProviderPicker: View {
    let models: ChatModelBrowser
    let dismiss: () -> Void

    var body: some View {
        let provider = models.backend
        let link = !models.inSettings
        let reload = { models.refresh(.reload) }
        switch models.connection {
        case .acp(_, _, let id):
            HermesModelPickerContent(
                catalog: models.catalog.acp, selected: id, loading: models.loading,
                showAISettingsLink: link, onReload: reload
            ) { id in select(provider) { ChatSettings.acpModel = id } }
        case .codex(_, let id):
            CodexModelPickerContent(
                catalog: models.catalog.codex, selected: id, loading: models.inSettings && models.loading,
                showAISettingsLink: link, onReload: reload
            ) { id in select(provider) { ChatSettings.codexModel = id } }
        case .gateway(let id, _):
            GatewayModelPickerContent(
                catalog: models.catalog.gateway, selected: id, loading: models.loading,
                showAISettingsLink: link, onReload: reload
            ) { id in select(provider) { ChatSettings.gatewayModel = id } }
        case .api(let model, _), .cli(_, let model):
            AnthropicModelList(selected: model) { model in select(provider) { ChatSettings.model = model } }
        case .compatible(let endpoint):
            EndpointSettings(kind: endpoint.kind, compact: true).id(endpoint.kind)
        }
    }

    private func select(_ provider: ChatBackendKind, _ save: () -> Void) {
        defer { dismiss() }
        guard ChatSettings.backend == provider else { return }
        save()
        NotificationCenter.default.post(name: .chatSettingsChanged, object: nil)
    }
}
