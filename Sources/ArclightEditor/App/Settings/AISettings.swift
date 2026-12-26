import ArclightCore
import SwiftUI

enum AISettingsDetail: Hashable {
    case direction, reviews, media
}

enum ChatSettingsLink {
    static func open(_ detail: AISettingsDetail? = nil) {
        (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI", detail: detail)
    }
}

struct AISettings: View {
    @Preference(Pref.chatFeature) private var chat = true
    @Binding var detail: AISettingsDetail?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(label: "Built-in chat") {
                HStack(spacing: 9) {
                    ThemedSwitch(isOn: $chat)
                    Text("External agents run separately.").font(UI.small).foregroundStyle(UI.dim)
                }
            }
            if chat {
                Hairline()
                SettingRow(label: "Connection", note: "Use a signed-in app or a provider key.") {
                    ChatSettingsView(detail: $detail)
                }
            }
            Hairline()
            SettingRow(label: "Image & 3D", note: "Optional cloud services") {
                AISettingsDisclosure(title: "Models and API keys", section: .media, detail: $detail) {
                    Text(
                        "Background removal works on this Mac. Connect Alibaba Cloud or fal.ai for image generation and other tools."
                    )
                    .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
                    ImageGenerationSettings()
                }
            }
        }
    }
}

struct AISettingsDisclosure<Content: View>: View {
    let title: String
    var summary: String? = nil
    let section: AISettingsDetail
    @Binding var detail: AISettingsDetail?
    @ViewBuilder let content: () -> Content

    var body: some View {
        let open = detail == section
        VStack(alignment: .leading, spacing: 8) {
            DisclosureButton(open: open, toggle: { withMotion(Motion.snappy) { detail = open ? nil : section } }) {
                HStack {
                    Text(title).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                    Spacer(minLength: 4)
                    if let summary {
                        Text(summary).font(UI.small).foregroundStyle(UI.label2).lineLimit(1)
                    }
                }.frame(minHeight: 23).contentShape(Rectangle())
            }
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content() }
        }.id(section)
    }
}

struct ImageGenerationSettings: View {
    @State private var enabled = ImageSettings.enabled
    @State private var models = ImageSettings.models
    @State private var showModelIds = false
    @State private var imagePopover = false
    @State private var model3DPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ThemedSwitch(
                    isOn: Binding(
                        get: { enabled },
                        set: { v in
                            enabled = v; ImageSettings.enabled = v
                        }
                    ))
                Text("Enable AI image generation").font(UI.small).foregroundStyle(UI.text)
            }
            Text(
                "Chat and external agents need your approval for each paid fal.ai request. Choose Allow Once in the macOS prompt to continue."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                let hasAlibaba = KeychainStore.alibabaKey() != nil
                StatusDot(color: hasAlibaba && enabled ? UI.success : UI.faint)
                Text(
                    hasAlibaba
                        ? "Alibaba Token Plan ready (Qwen Image 3.0 Pro, Wan 2.7 Image / Pro)"
                        : "Alibaba Token Plan not found (set ALIBABA_TOKEN_PLAN_API_KEY in ~/.hermes/.env)"
                )
                .font(UI.small).foregroundStyle(UI.label2)
            }
            APIKeyField(
                name: "fal.ai API key", read: { KeychainStore.falKey() }, write: KeychainStore.setFalKey,
                ready: enabled ? "Ready" : "Key saved, turned off", on: enabled,
                missing: "Optional — add a fal.ai key for Fill, Expand, Upscale, Depth & 3D",
                link: ("Open fal.ai", URL(string: "https://fal.ai/dashboard/keys")!))
            imagePicker
            model3DPicker
            Text(
                "Alibaba Token Plan models run under your Token Plan; fal.ai models bill per result. Auto picks per request: Seedream 5.5 for photos and cut-outs, GPT Image 2.6 for graphics and lettering, Z-Image Turbo for drafts."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true).frame(
                maxWidth: 420, alignment: .leading)
            DisclosureButton(open: showModelIds, toggle: { withMotion(Motion.snappy) { showModelIds.toggle() } }) {
                Text("Custom model ids").font(UI.small).foregroundStyle(UI.label2)
            }
            if showModelIds {
                VStack(alignment: .leading, spacing: 6) {
                    model("Generate", \.generate)
                    model("Image → 3D", \.model3D)
                    model("Fill / expand", \.fill)
                    model("Background", \.removeBackground)
                    model("Upscale", \.upscale)
                    model("Depth", \.depth)
                    Button("Reset to defaults") {
                        models = FalProvider.Models(); ImageSettings.models = models
                    }
                    .buttonStyle(PillButtonStyle()).controlSize(.small)
                }
                .padding(.top, 2)
            }
        }
    }

    private var imagePicker: some View {
        HStack(spacing: 6) {
            Text("Images").font(UI.small).foregroundStyle(UI.label2).frame(width: 76, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { imagePopover.toggle() }) {
                Text(ImageModelList.label(models.generate, autoLabel: "Auto (recommended)"))
                    .font(UI.font).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 320)
            .fastPopover(isPresented: $imagePopover, edge: .bottom, align: .leading) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ImageModelList(selected: models.generate, autoTitle: "Auto (recommended)") { id in
                            models.generate = id; ImageSettings.models = models; imagePopover = false
                        }
                    }
                }
                .frame(height: 310)
                .popoverChrome(width: 340)
            }
        }
    }

    private var model3DPicker: some View {
        HStack(spacing: 6) {
            Text("3D models").font(UI.small).foregroundStyle(UI.label2).frame(width: 76, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { model3DPopover.toggle() }) {
                Text(ImageModelList.label(models.model3D, autoLabel: "Auto (recommended)"))
                    .font(UI.font).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 320)
            .fastPopover(isPresented: $model3DPopover, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 2) {
                    SmallCapsLabel("3D Models (fal.ai)").padding(.horizontal, 6).padding(.bottom, 2)
                    Model3DList(selected: models.model3D, autoTitle: "Auto (recommended)") { id in
                        models.model3D = id; ImageSettings.models = models; model3DPopover = false
                    }
                }
                .popoverChrome(width: 340)
            }
        }
    }

    private func model(_ label: String, _ kp: WritableKeyPath<FalProvider.Models, String>) -> some View {
        HStack(spacing: 6) {
            Text(label).font(UI.small).foregroundStyle(UI.label2).frame(width: 90, alignment: .leading)
            ThemedTextField(
                placeholder: "",
                text: Binding(
                    get: { models[keyPath: kp] },
                    set: {
                        models[keyPath: kp] = $0; ImageSettings.models = models
                    }),
                mono: true
            )
            .frame(maxWidth: 240)
        }
    }
}

struct APIKeyField: View {
    let name: String
    let read: () -> String?
    let write: (String?) throws -> Void
    let ready: String
    var on = true
    let missing: String
    let link: (title: String, url: URL)?
    var changed: () -> Void = {}
    @State private var key = ""
    @State private var message: String?
    private var saved: Bool { read() != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ThemedSecureField(
                    placeholder: saved ? "Key saved — paste a new one to replace it" : name,
                    text: $key
                ) {
                    if !key.isEmpty { save(key) }
                }
                .frame(maxWidth: 300)
                Button("Save") { save(key) }.buttonStyle(PillButtonStyle(primary: true)).disabled(key.isEmpty)
                if saved { Button("Remove") { save(nil) }.buttonStyle(PillButtonStyle()) }
            }
            HStack(spacing: 6) {
                StatusDot(color: saved && on ? UI.success : UI.faint)
                Text(saved ? ready : missing).font(UI.small).foregroundStyle(UI.label2)
                if !saved, let link {
                    Link(link.title, destination: link.url).font(UI.small).foregroundStyle(UI.focus)
                        .buttonStyle(.plain).cursor(.pointingHand)
                }
            }
            if let message { Text(message).font(UI.small).foregroundStyle(UI.dim) }
        }
    }

    private func save(_ k: String?) {
        do {
            try write(k)
            key = ""
            message = k == nil ? "Key removed" : "Key saved in your Keychain"
            changed()
        } catch { message = "\(error)" }
    }
}
