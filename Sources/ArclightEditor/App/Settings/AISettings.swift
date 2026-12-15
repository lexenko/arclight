import ArclightCore
import SwiftUI

struct AISettings: View {
    @Preference(Pref.chatFeature) private var chat = true
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Built-in chat", note: "Turn off to disconnect chat. External MCP clients run independently."
            ) {
                ThemedSwitch(isOn: $chat)
            }
            if chat {
                SettingRow(
                    label: "Connection",
                    note:
                        "Choose how Arclight talks to your AI. Use a signed-in command-line app or enter a provider API key."
                ) { ChatSettingsView() }
            }
            Hairline()
            SettingRow(
                label: "Image & 3D",
                note:
                    "Optional. Supports Alibaba Cloud Token Plan (from ~/.hermes/.env) and fal.ai for images, Fill, Expand, Upscale, Depth & 3D. Background removal always works on-device."
            ) { ImageGenerationSettings() }
        }
    }
}

struct ImageGenerationSettings: View {
    @State private var enabled = ImageSettings.enabled
    @State private var confirmPaid = ImageSettings.confirmPaidGeneration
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
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    ThemedSwitch(
                        isOn: Binding(
                            get: { confirmPaid },
                            set: { v in
                                confirmPaid = v; ImageSettings.confirmPaidGeneration = v
                            }
                        ))
                    Text("Ask before paid fal.ai generation").font(UI.small).foregroundStyle(UI.text)
                }
                Text(
                    "Blocks paid fal.ai calls in chat until you approve; on-device tools, Codex built-in image_gen, and Alibaba Token Plan run freely."
                )
                .font(.system(size: 10.5)).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            }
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
    let link: (title: String, url: URL)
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
                if !saved { Link(link.title, destination: link.url).font(UI.small) }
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
