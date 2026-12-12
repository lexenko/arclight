import AppKit
import ArclightCore
import SwiftUI

/// Settings ▸ AI: in-app chat connection (Anthropic API, Hermes CLI, or Claude CLI) and AI image/3D models.
struct AISettings: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Chat",
                note:
                    "Connect the in-app chat using an Anthropic API key, Hermes CLI, or your local Claude CLI."
            ) { ChatSettingsView() }
            Hairline()
            SettingRow(
                label: "Image & 3D",
                note:
                    "Optional. Supports Alibaba Cloud Token Plan (from ~/.hermes/.env) and fal.ai for images, Fill, Expand, Upscale, Depth & 3D. Background removal always works on-device."
            ) { ImageGenerationSettings() }
        }
    }
}

/// Settings ▸ MCP: external coding agents connected to Arclight over stdio MCP.
struct MCPSettings: View {
    let doc: EditorDocument?
    @ObservedObject private var monitor = AgentMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(
                label: "Connected",
                note: "External AI agents connected to Arclight right now. Each agent session runs its own MCP server."
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    if monitor.agents.isEmpty {
                        HStack(spacing: 7) {
                            StatusDot(color: UI.faint)
                            Text("No AI agent connected").font(UI.font).foregroundStyle(UI.label2)
                        }
                        .padding(.top, 2)
                    }
                    ForEach(monitor.agents) { AgentRow(agent: $0, project: doc?.url) }
                }
                .animation(Motion.snappy, value: monitor.agents.map(\.pid))
            }
            Hairline()
            SettingRow(
                label: "Connect an agent",
                note: "Let standalone coding agents (Claude Code, Cursor, Codex, VS Code…) read and edit Arclight projects via MCP."
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    SmallCapsLabel("Claude Code")
                    CodeBox(text: MCPSetup.claudeCodeCommand)
                    CopyButton(
                        title: "Copy command", value: { MCPSetup.claudeCodeCommand }, symbol: "terminal",
                        primary: true)
                    SmallCapsLabel("Other MCP clients (Cursor, Codex, VS Code…)").padding(.top, 4)
                    CodeBox(text: MCPSetup.configJSON)
                    CopyButton(title: "Copy config", value: { MCPSetup.configJSON }, symbol: "curlybraces")
                    if let doc {
                        SmallCapsLabel("This project").padding(.top, 4)
                        HStack(spacing: 8) {
                            Text(doc.url.tildePath).font(UI.monoSmall).foregroundStyle(UI.label2)
                                .lineLimit(1).truncationMode(.middle)
                            CopyButton(title: "Copy path", value: { doc.url.path }, symbol: "folder")
                        }
                    }
                }
            }
        }
    }
}

/// Image generation provider settings (Alibaba Token Plan + optional fal.ai) using custom Arclight controls.
struct ImageGenerationSettings: View {
    @State private var enabled = ImageSettings.enabled
    @State private var models = ImageSettings.models
    @State private var showModelIds = false
    @State private var imagePopover = PopoverToggle()
    @State private var model3DPopover = PopoverToggle()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ThemedSwitch(isOn: Binding(
                    get: { enabled },
                    set: { v in enabled = v; ImageSettings.enabled = v }
                ))
                Text("Enable AI image generation").font(UI.small).foregroundStyle(UI.text)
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
                Text(displayName(models.generate, in: ModelCatalog.alibabaImages + ModelCatalog.images))
                    .font(UI.font).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 320)
            .fastPopover(isPresented: $imagePopover.presented, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 4) {
                    SmallCapsLabel("Alibaba Token Plan").padding(.horizontal, 6)
                    ForEach(ModelCatalog.alibabaImages) { e in
                        OptionRow(title: e.label, detail: "\(e.priceNote) · \(e.bestFor)", on: models.generate == e.id) {
                            models.generate = e.id; ImageSettings.models = models; imagePopover.dismiss()
                        }
                    }
                    SmallCapsLabel("fal.ai").padding(.horizontal, 6).padding(.top, 6)
                    OptionRow(title: "Auto (recommended)", detail: "Best model for each picture", on: models.generate == ModelCatalog.auto) {
                        models.generate = ModelCatalog.auto; ImageSettings.models = models; imagePopover.dismiss()
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(ModelCatalog.images) { e in
                                OptionRow(
                                    title: e.label,
                                    detail: "\(e.priceNote) · \(e.bestFor)" + (e.expensive ? " (expensive)" : ""),
                                    on: models.generate == e.id
                                ) {
                                    models.generate = e.id; ImageSettings.models = models; imagePopover.dismiss()
                                }
                            }
                        }
                    }
                    .frame(height: 190)
                }
                .popoverChrome(width: 340)
            }
        }
    }

    private var model3DPicker: some View {
        HStack(spacing: 6) {
            Text("3D models").font(UI.small).foregroundStyle(UI.label2).frame(width: 76, alignment: .leading)
            FieldButton(spacing: 6, height: 26, action: { model3DPopover.toggle() }) {
                Text(displayName(models.model3D, in: ModelCatalog.models3D))
                    .font(UI.font).foregroundStyle(UI.text).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: 320)
            .fastPopover(isPresented: $model3DPopover.presented, edge: .bottom, align: .leading) {
                VStack(alignment: .leading, spacing: 2) {
                    SmallCapsLabel("3D Models (fal.ai)").padding(.horizontal, 6).padding(.bottom, 2)
                    OptionRow(
                        title: "Auto (recommended)", detail: "Trellis 2 ($0.30), Trellis ($0.02) for drafts",
                        on: models.model3D == ModelCatalog.auto
                    ) {
                        models.model3D = ModelCatalog.auto; ImageSettings.models = models; model3DPopover.dismiss()
                    }
                    ForEach(ModelCatalog.models3D) { e in
                        OptionRow(
                            title: e.label,
                            detail: "\(e.priceNote) · \(e.bestFor)" + (e.expensive ? " (expensive)" : ""),
                            on: models.model3D == e.id
                        ) {
                            models.model3D = e.id; ImageSettings.models = models; model3DPopover.dismiss()
                        }
                    }
                }
                .popoverChrome(width: 340)
            }
        }
    }

    private func displayName(_ id: String, in entries: [ModelCatalog.Entry]) -> String {
        if id == ModelCatalog.auto { return "Auto (recommended)" }
        return entries.first(where: { $0.id == id })?.label ?? ModelCatalog.entry(id)?.label ?? id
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

/// An API key kept in the Keychain: the field with Save / Remove, whether a key is saved, and where to get one.
struct APIKeyField: View {
    let name: String
    let read: () -> String?
    let write: (String?) throws -> Void
    /// The status with a key saved; `on` false greys its dot (the feature is turned off).
    let ready: String
    var on = true
    /// The status without a key, and where to get one.
    let missing: String
    let link: (title: String, url: URL)
    /// After a key was saved or removed.
    var changed: () -> Void = {}
    @State private var key = ""
    @State private var message: String?
    /// Keychain reads are cached, and saving sets `message`, so the view redraws with the new answer.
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
