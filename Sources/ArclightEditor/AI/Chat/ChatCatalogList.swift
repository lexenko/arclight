import SwiftUI

struct ChatCatalogList<Rows: View>: View {
    let title: String
    let placeholder: String
    let reloadHelp: String
    let loading: Bool
    let onReload: (() -> Void)?
    let showAISettingsLink: Bool
    @Binding var filter: String
    var providers: [String] = []
    var provider: Binding<String?> = .constant(nil)
    var trimPlanNames = false
    @ViewBuilder var rows: () -> Rows
    @Namespace private var providerNS

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SmallCapsLabel(title)
                Spacer()
                if loading {
                    ProgressView().controlSize(.mini)
                } else if let onReload {
                    IconButton(symbol: "arrow.clockwise", help: reloadHelp, action: onReload)
                }
            }
            ThemedTextField(placeholder: placeholder, text: $filter)
            if providers.count > 1 { providerBar }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2, content: rows)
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
        .onDisappear { filter = "" }
    }

    private var providerBar: some View {
        let active = provider.wrappedValue
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ProviderChip(title: "All", on: active == nil, namespace: providerNS) {
                    provider.wrappedValue = nil
                }
                ForEach(providers, id: \.self) { name in
                    ProviderChip(
                        title: trimPlanNames ? name.replacingOccurrences(of: " (Token Plan)", with: "") : name,
                        on: active == name, namespace: providerNS
                    ) {
                        provider.wrappedValue = active == name ? nil : name
                    }
                }
            }
            .animation(Motion.snappy, value: active)
        }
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
