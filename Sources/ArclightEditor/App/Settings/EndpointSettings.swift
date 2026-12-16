import ArclightCore
import SwiftUI

struct EndpointSettings: View {
    let kind: ChatBackendKind
    var compact = false
    @State private var endpoint: ChatEndpoint?
    @State private var invalid = false
    @State private var list = [String]()
    @State private var filter = ""
    @State private var loading = false
    @State private var message = ""
    @State private var keyRevision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let e = endpoint {
                if !compact {
                    if e.editable {
                        SettingRow(label: "Base URL") {
                            TextCommitField(text: e.base, mono: true, placeholder: "https://example.com/v1") { base in
                                guard let next = ChatEndpoint(kind: kind, base: base, model: e.model), next.url != nil
                                else {
                                    invalid = true
                                    return
                                }
                                invalid = false
                                save(next)
                            }
                        }
                        Text(
                            invalid
                                ? "Address unchanged. Use HTTPS or a local loopback URL without credentials or a query."
                                : "Use the server’s OpenAI-compatible base URL. HTTP is available on localhost."
                        )
                        .font(UI.small).foregroundStyle(invalid ? UI.warning : UI.dim)
                    }
                    if e.url != nil {
                        APIKeyField(
                            name: e.requiresKey ? "API key" : "API key (optional)",
                            read: { KeychainStore.endpointKey(e) },
                            write: { try KeychainStore.setEndpointKey($0, for: e) }, ready: "Key available",
                            missing: e.requiresKey ? "API key required" : "Keyless connection",
                            link: keyLink,
                            changed: {
                                keyRevision += 1
                                list = []
                                notify()
                            }
                        ).id(e.base + String(keyRevision))
                    }
                }
                if e.url != nil {
                    HStack {
                        Text("Model").font(UI.small).foregroundStyle(UI.label2)
                        TextCommitField(text: e.model, mono: true, placeholder: "Exact model ID") { id in
                            if let next = ChatEndpoint(kind: kind, base: e.base, model: id) { save(next) }
                        }
                        Button(loading ? "Loading…" : "Browse") { load(e) }
                            .buttonStyle(PillButtonStyle(compact: true)).disabled(
                                loading || (e.requiresKey && KeychainStore.endpointKey(e) == nil))
                    }
                    if !list.isEmpty {
                        ThemedTextField(placeholder: "Filter models", text: $filter)
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(
                                    list.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) },
                                    id: \.self
                                ) { id in
                                    OptionRow(title: id, on: id == e.model) {
                                        if let next = ChatEndpoint(kind: kind, base: e.base, model: id) { save(next) }
                                    }
                                }
                            }
                        }.frame(height: 150)
                    }
                    if !message.isEmpty {
                        Text(message).font(UI.small).foregroundStyle(UI.warning).fixedSize(
                            horizontal: false, vertical: true)
                    }
                }
                if compact {
                    Button("Chat & AI settings…") { ChatSettingsLink.open() }.buttonStyle(
                        PillButtonStyle(compact: true))
                } else {
                    Text("Choose a model with tool calling for project edits. Previews require image input.").font(
                        UI.small
                    ).foregroundStyle(UI.dim)
                }
            }
        }
        .onAppear { endpoint = ChatSettings.endpoint(kind) }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            let value = ChatSettings.endpoint(kind)
            if value?.url != endpoint?.url { list = []; message = "" }
            endpoint = value
        }
    }

    private var keyLink: (title: String, url: URL)? {
        switch kind {
        case .openAI: return ("OpenAI keys", URL(string: "https://platform.openai.com/api-keys")!)
        case .openRouter: return ("OpenRouter keys", URL(string: "https://openrouter.ai/settings/keys")!)
        default: return nil
        }
    }

    private func save(_ value: ChatEndpoint) {
        if endpoint?.url != value.url { list = []; message = "" }
        endpoint = value
        ChatSettings.saveEndpoint(value)
        notify()
    }

    private func notify() { NotificationCenter.default.post(name: .chatSettingsChanged, object: nil) }

    private func load(_ e: ChatEndpoint) {
        loading = true; message = ""; filter = ""
        Task { @MainActor in
            defer { loading = false }
            do {
                let ids = try await e.models(key: KeychainStore.endpointKey(e))
                if e.url == endpoint?.url { list = ids }
            } catch {
                if e.url == endpoint?.url { message = String(describing: error) }
            }
        }
    }
}
