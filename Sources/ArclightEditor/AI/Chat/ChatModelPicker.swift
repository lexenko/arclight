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
    @Namespace private var providerNS

    private var providers: [String] {
        var order: [String] = []
        for m in catalog.models {
            let p = m.provider.isEmpty ? "Other" : m.provider
            if !order.contains(p) { order.append(p) }
        }
        let activeId = selected.isEmpty ? (catalog.current ?? "") : selected
        if let activeProvider = catalog.models.first(where: { $0.id == activeId })?.provider,
            !activeProvider.isEmpty, let idx = order.firstIndex(of: activeProvider), idx > 0
        {
            order.remove(at: idx)
            order.insert(activeProvider, at: 0)
        }
        return order
    }

    private var filtered: [HermesModelOption] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalog.models.filter { m in
            if showProviderFilter, let pf = providerFilter {
                let p = m.provider.isEmpty ? "Other" : m.provider
                if p != pf { return false }
            }
            guard !q.isEmpty else { return true }
            return m.shortName.lowercased().contains(q)
                || m.provider.lowercased().contains(q)
                || m.id.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SmallCapsLabel("Hermes Model")
                Spacer()
                if loading {
                    ProgressView().controlSize(.mini)
                } else if let onReload {
                    IconButton(symbol: "arrow.clockwise", help: "Reload Hermes models", action: onReload)
                }
            }
            ThemedTextField(placeholder: "Filter models…", text: $filter)
            if showProviderFilter, providers.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ProviderChip(title: "All", on: providerFilter == nil, namespace: providerNS) {
                            providerFilter = nil
                        }
                        ForEach(providers, id: \.self) { p in
                            ProviderChip(
                                title: p.replacingOccurrences(of: " (Token Plan)", with: ""),
                                on: providerFilter == p, namespace: providerNS
                            ) {
                                providerFilter = (providerFilter == p) ? nil : p
                            }
                        }
                    }
                    .animation(Motion.snappy, value: providerFilter)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let defDetail =
                        catalog.current.map { "Default: \(HermesModelOption.shortId($0))" }
                        ?? "From ~/.hermes/config.yaml"
                    OptionRow(title: "Hermes default", detail: defDetail, on: selected.isEmpty) {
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
                                ? "No models found. Check Hermes in Settings ▸ AI."
                                : "No matching models."
                        )
                        .font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 8).padding(.horizontal, 6)
                    }
                }
            }
            .frame(height: 220)
            if showAISettingsLink {
                HStack {
                    Spacer()
                    Button("AI settings…") { ChatSettingsLink.open() }
                        .buttonStyle(HoverButtonStyle(name: "open ai settings", height: 22))
                }
            }
        }
        .onAppear {
            if showProviderFilter, providerFilter == nil, let active = providers.first, providers.count > 1,
                filter.isEmpty
            {
                providerFilter = active
            }
        }
        .onDisappear { filter = "" }
    }
}

private struct ProviderChip: View {
    let title: String
    let on: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button {
            withMotion(Motion.snappy) { action() }
        } label: {
            Text(title).font(.system(size: 10.5, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? UI.onAccent : hover ? UI.text : UI.label2)
                .padding(.horizontal, 8).frame(height: 21)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 5).fill(UI.accent)
                            .matchedGeometryEffect(id: "prov", in: namespace)
                    } else {
                        RoundedRectangle(cornerRadius: 5).fill(hover ? UI.hover : UI.raised)
                    }
                }
                .overlay {
                    if !on {
                        RoundedRectangle(cornerRadius: 5).stroke(UI.border, lineWidth: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}

struct CLIDetectRow: View {
    let placeholder: String
    let notFound: String
    @Binding var path: String
    let found: String?
    let checking: Bool
    let detect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ThemedTextField(placeholder: placeholder, text: $path, mono: true, onSubmit: detect)
                    .frame(maxWidth: 300)
                Button("Detect", action: detect)
                    .buttonStyle(PillButtonStyle())
                    .disabled(checking)
            }
            HStack(spacing: 6) {
                StatusDot(color: found == nil ? UI.faint : UI.success)
                Text(checking ? "Looking…" : found ?? notFound)
                    .font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.middle)
            }
        }
    }
}
