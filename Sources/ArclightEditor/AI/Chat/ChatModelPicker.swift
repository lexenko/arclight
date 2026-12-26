import ArclightCore
import SwiftUI

struct AnthropicModelList: View {
    let selected: ChatModel
    let onSelect: (ChatModel) -> Void

    var body: some View {
        SmallCapsLabel("Anthropic Model")
        ForEach(ChatModel.allCases, id: \.self) { m in
            OptionRow(title: m.label, detail: m.summary, on: m == selected) {
                onSelect(m)
            }
        }
    }
}

struct GatewayModelPickerContent: View {
    let catalog: [GatewayModelOption]
    let selected: String
    var loading = false
    var showAISettingsLink = false
    var onReload: (() -> Void)? = nil
    let onSelect: (String) -> Void

    @State private var filter = ""
    @State private var providerFilter: String?

    private var activeID: String { selected.isEmpty ? ChatSettings.defaultGatewayModel : selected }

    var body: some View {
        let search = ChatCatalogSearch(catalog, text: filter, provider: providerFilter)
        let filtered = search.matches
        let q = search.query
        ChatCatalogList(
            title: "Vercel AI Gateway Model", placeholder: "Filter or type provider/model…",
            reloadHelp: "Reload gateway models", loading: loading,
            onReload: onReload, showAISettingsLink: showAISettingsLink, filter: $filter,
            providers: search.providers, provider: $providerFilter
        ) {
            if q.contains("/"), !filtered.contains(where: { $0.id == q }) {
                OptionRow(title: "Use “\(q)”", detail: "Custom Vercel AI Gateway model id", on: activeID == q) {
                    onSelect(q)
                }
            }
            ForEach(filtered) { m in
                OptionRow(title: m.shortName, detail: detailText(m), on: activeID == m.id) {
                    onSelect(m.id)
                }
            }
            if !loading, filtered.isEmpty, !q.contains("/") {
                Text("No matching models. Type provider/model to use a custom id.")
                    .font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 8).padding(.horizontal, 6)
            }
        }
    }

    private func detailText(_ m: GatewayModelOption) -> String {
        guard let ctx = m.contextWindow, ctx > 0 else { return m.id }
        let label = ctx >= 1_000_000 ? "\(ctx / 1_000_000)M ctx" : "\(ctx / 1000)k ctx"
        return "\(m.provider) · \(label)"
    }
}

struct HermesModelPickerContent: View {
    let catalog: HermesModelCatalog.Snapshot
    let selected: String
    var loading = false
    var showProviderFilter = true
    var showAISettingsLink = false
    var onReload: (() -> Void)? = nil
    let onSelect: (String) -> Void

    @State private var filter = ""
    @State private var providerFilter: String?

    var body: some View {
        let activeID = selected.isEmpty ? (catalog.current ?? "") : selected
        let search = ChatCatalogSearch(
            catalog.models, text: filter, provider: showProviderFilter ? providerFilter : nil, acpSelection: activeID)
        let filtered = search.matches
        let providers = search.providers
        ChatCatalogList(
            title: "Model", placeholder: "Filter models…", reloadHelp: "Reload models", loading: loading,
            onReload: onReload, showAISettingsLink: showAISettingsLink, filter: $filter,
            providers: showProviderFilter ? providers : [], provider: $providerFilter, trimPlanNames: true
        ) {
            let defDetail =
                catalog.current.map { "Default: \(HermesModelOption.shortId($0))" }
                ?? "From ~/.hermes/config.yaml"
            OptionRow(title: "CLI default", detail: defDetail, on: selected.isEmpty) {
                onSelect("")
            }
            ForEach(filtered) { m in
                OptionRow(
                    title: m.shortName,
                    detail: m.provider.isEmpty ? m.id : m.provider,
                    on: selected == m.id
                ) {
                    onSelect(m.id)
                }
            }
            if !loading, filtered.isEmpty {
                Text(
                    catalog.models.isEmpty
                        ? "No models found. Check connection in Settings ▸ Chat & AI."
                        : "No matching models."
                )
                .font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 8).padding(.horizontal, 6)
            }
        }
        .onAppear {
            if showProviderFilter, providerFilter == nil, let active = providers.first, providers.count > 1,
                filter.isEmpty
            {
                providerFilter = active
            }
        }
    }
}

struct CodexModelPickerContent: View {
    let catalog: CodexModelCatalog.Snapshot
    let selected: String
    var loading = false
    var showAISettingsLink = false
    var onReload: (() -> Void)? = nil
    let onSelect: (String) -> Void

    @State private var filter = ""

    var body: some View {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = q.lowercased()
        let filtered =
            needle.isEmpty
            ? catalog.models
            : catalog.models.filter {
                $0.name.lowercased().contains(needle) || $0.id.lowercased().contains(needle)
                    || $0.summary.lowercased().contains(needle)
            }
        let defDetail = catalog.current.map { "Default: \($0)" } ?? "From ~/.codex/config.toml"
        ChatCatalogList(
            title: "Codex Model", placeholder: "Filter or type model id…",
            reloadHelp: "Reload Codex models", loading: loading, onReload: onReload,
            showAISettingsLink: showAISettingsLink, filter: $filter
        ) {
            OptionRow(title: "Codex default", detail: defDetail, on: selected.isEmpty) {
                onSelect("")
            }
            if !q.isEmpty, !catalog.models.contains(where: { $0.id == q }) {
                OptionRow(title: "Use “\(q)”", detail: "Custom Codex model id", on: selected == q) {
                    onSelect(q)
                }
            }
            ForEach(filtered) { m in
                OptionRow(title: m.name, detail: detailText(m), on: selected == m.id) {
                    onSelect(m.id)
                }
            }
            if !loading, filtered.isEmpty, q.isEmpty {
                Text("No models found. Check Codex CLI in Settings ▸ Chat & AI.")
                    .font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 8).padding(.horizontal, 6)
            }
        }
    }

    private func detailText(_ m: CodexModelOption) -> String {
        var parts: [String] = []
        if !m.summary.isEmpty { parts.append(m.summary) }
        if let ctx = m.contextWindow, ctx > 0 {
            let label = ctx >= 1_000_000 ? "\(ctx / 1_000_000)M ctx" : "\(ctx / 1000)k ctx"
            parts.append(label)
        }
        return parts.isEmpty ? m.id : parts.joined(separator: " · ")
    }
}
