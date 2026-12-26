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
    @Namespace private var providerNS

    private var activeID: String { selected.isEmpty ? ChatSettings.defaultGatewayModel : selected }

    private var providers: [String] {
        var order: [String] = []
        for m in catalog where !order.contains(m.provider) && !m.provider.isEmpty { order.append(m.provider) }
        return order
    }

    private var filtered: [GatewayModelOption] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalog.filter { m in
            if let pf = providerFilter, m.provider != pf { return false }
            guard !q.isEmpty else { return true }
            return m.shortName.lowercased().contains(q)
                || m.provider.lowercased().contains(q)
                || m.id.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SmallCapsLabel("Vercel AI Gateway Model")
                Spacer()
                if loading {
                    ProgressView().controlSize(.mini)
                } else if let onReload {
                    IconButton(symbol: "arrow.clockwise", help: "Reload gateway models", action: onReload)
                }
            }
            ThemedTextField(placeholder: "Filter or type provider/model…", text: $filter)
            if providers.count > 1 { providerBar }
            modelList
            if showAISettingsLink {
                HStack {
                    Spacer()
                    Button("AI settings…") { ChatSettingsLink.open() }
                        .buttonStyle(HoverButtonStyle(name: "open ai settings", height: 22))
                }
            }
        }
        .onDisappear { filter = "" }
    }

    private var providerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ProviderChip(title: "All", on: providerFilter == nil, namespace: providerNS) {
                    providerFilter = nil
                }
                ForEach(providers, id: \.self) { p in
                    ProviderChip(title: p, on: providerFilter == p, namespace: providerNS) {
                        providerFilter = (providerFilter == p) ? nil : p
                    }
                }
            }
            .animation(Motion.snappy, value: providerFilter)
        }
    }

    private var modelList: some View {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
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
        .frame(height: 220)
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
                SmallCapsLabel("Model")
                Spacer()
                if loading {
                    ProgressView().controlSize(.mini)
                } else if let onReload {
                    IconButton(symbol: "arrow.clockwise", help: "Reload models", action: onReload)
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

struct CodexModelPickerContent: View {
    let catalog: CodexModelCatalog.Snapshot
    let selected: String
    var loading = false
    var showAISettingsLink = false
    var onReload: (() -> Void)? = nil
    let onSelect: (String) -> Void

    @State private var filter = ""

    private var filtered: [CodexModelOption] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return catalog.models }
        return catalog.models.filter {
            $0.name.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
                || $0.summary.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SmallCapsLabel("Codex Model")
                Spacer()
                if loading {
                    ProgressView().controlSize(.mini)
                } else if let onReload {
                    IconButton(symbol: "arrow.clockwise", help: "Reload Codex models", action: onReload)
                }
            }
            ThemedTextField(placeholder: "Filter or type model id…", text: $filter)
            modelList
            if showAISettingsLink {
                HStack {
                    Spacer()
                    Button("AI settings…") { ChatSettingsLink.open() }
                        .buttonStyle(HoverButtonStyle(name: "open ai settings", height: 22))
                }
            }
        }
        .onDisappear { filter = "" }
    }

    private var modelList: some View {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let defDetail = catalog.current.map { "Default: \($0)" } ?? "From ~/.codex/config.toml"
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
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
        .frame(height: 220)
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

struct CLIDetectRow: View {
    let placeholder: String
    let notFound: String
    @Binding var path: String
    let found: String?
    let checking: Bool
    let detect: () -> Void
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let found, !editing {
                Button {
                    editing = true
                } label: {
                    HStack(spacing: 6) {
                        StatusDot(color: UI.success)
                        Text(found).font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "pencil").font(UI.small).foregroundStyle(UI.dim)
                    }.frame(minHeight: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).cursor(.pointingHand).help("Change the command path or check again")
                    .accessibilityLabel("Edit command path").accessibilityValue(found)
            } else {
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
        .onChange(of: checking) { _, busy in if !busy && found != nil { editing = false } }
    }
}
