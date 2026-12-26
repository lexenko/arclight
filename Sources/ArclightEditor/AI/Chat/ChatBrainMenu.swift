import ArclightCore
import SwiftUI

struct ChatBrainMenu: View {
    @State private var models = ChatModelBrowser(inSettings: false)
    private var backend: ChatBackendKind { models.backend }
    @State private var modelPopover = false
    @State private var effort = ChatSettings.effort
    @State private var effortPopover = false

    private var modelDisplayName: String { models.displayName }

    var body: some View {
        // The floating panel can be as narrow as 280 pt. Queue and Stop
        // share this row, so size the labels from the space actually left.
        GeometryReader { space in
            let width = space.size.width
            let compact = !models.isEndpoint && width < 144
            let effortWidth: CGFloat = effort == .medium ? 70 : 50
            let modelWidth: CGFloat = compact ? 48 : 104
            HStack(spacing: 2) {
                modelButton(compact: compact)
                if !models.isEndpoint {
                    effortButton(compact: width < modelWidth + effortWidth).fixedSize()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 24)
        .onAppear { models.refresh(.appear) }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in
            models.refresh(.settingsChanged)
            effort = ChatSettings.effort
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
                ChatProviderPicker(models: models) { modelPopover = false }
                    .onAppear { models.refresh(.appear) }
            }
            .popoverChrome(
                width: (backend.acp != nil || backend == .codex)
                    ? 310 : (backend == .gateway || models.isEndpoint) ? 340 : 250)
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
