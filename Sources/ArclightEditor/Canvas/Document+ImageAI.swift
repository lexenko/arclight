import AppKit
import ArclightCore
import SwiftUI

enum AIPromptKind: String { case generate, fill, expand }

extension EditorDocument {
    var falProvider: ImageProvider? { ImageSettings.enabled ? KeychainStore.falProvider() : nil }
    var imageProvider: ImageProvider? { ImageSettings.enabled ? KeychainStore.imageProvider() : nil }
    var hasFal: Bool { ImageSettings.enabled && KeychainStore.falKey() != nil }
    var hasImageGen: Bool { ImageSettings.enabled && KeychainStore.hasAnyImageKey }

    var selectedImageLayer: String? {
        guard let id = selection, scene.node(id)?.type == "image" else { return nil }
        return id
    }

    private struct ImageSource: Equatable {
        let modified: Date?
        let size: Int?
        let inode: UInt64?

        init?(layer: String?, scene: Scene, assets: URL) {
            guard let layer, case .value(let value)? = scene.node(layer)?.props["src"],
                let path = value.string
            else { return nil }
            let file = AssetPath.url(path, assets: assets)
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            modified = attributes?[.modificationDate] as? Date
            size = attributes?[.size] as? Int
            inode = attributes?[.systemFileNumber] as? UInt64
        }
    }

    func cancelAssetJob() {
        guard assetTask != nil else { return }
        assetTask?.cancel()
        assetTask = nil
        busy = nil
    }

    /// The worker may finish writing an asset after navigation. Only its original inputs can receive the edit.
    func runAssetJob<Value: Sendable>(
        _ label: String, allowEmpty: Bool = false,
        work: @escaping @Sendable (Scene, Project, ProjectStore) async throws -> (String, Value),
        apply: @escaping @MainActor @Sendable (EditorDocument, Value) -> Void
    ) {
        guard assetTask == nil, busy == nil else { flash("Still working on the last one…"); return }
        guard allowEmpty || target != .none, !inGesture, saveNow().succeeded else { return }
        let s = scene, p = project, st = store, origin = target, layer = selection
        let source = ImageSource(layer: layer, scene: s, assets: assets)
        busy = label
        assetTask = Task.detached { [weak self] in
            let result: Result<(String, Value), Error>
            do {
                try Task.checkCancellation()
                result = .success(try await work(s, p, st))
            } catch { result = .failure(error) }
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.assetTask = nil
                if self.busy == label { self.busy = nil }
                switch result {
                case .failure(let error): self.flash("\(error)")
                case .success(let output):
                    let (asset, value) = output
                    self.poll(force: true)
                    guard self.target == origin, self.scene == s, self.project == p, self.selection == layer,
                        !self.inGesture, self.savePending == nil, self.reloadFailure == nil, self.saveFailure == nil,
                        ImageSource(layer: layer, scene: s, assets: self.assets) == source
                    else {
                        self.libraryVersion += 1
                        self.flash("Saved \(asset) to Assets. The original edit is no longer current.")
                        return
                    }
                    apply(self, value)
                }
            }
        }
    }

    func runImageAI(
        _ label: String, _ work: @escaping @Sendable (Scene, Project, ProjectStore) async throws -> ImageAI.Result
    ) {
        runAssetJob(label) { s, p, st in
            let result = try await work(s, p, st)
            return (result.asset, result)
        } apply: { doc, result in
            guard !result.ops.isEmpty else { doc.flash("Saved \(result.asset) to Assets"); return }
            guard doc.apply(result.ops), doc.saveNow().succeeded else { return }
            if !result.layer.isEmpty { doc.selection = result.layer }
            doc.flash(result.summary.prefix(1).uppercased() + result.summary.dropFirst())
        }
    }

    func removeBackground() {
        guard let id = selectedImageLayer else { flash("Select an image layer first"); return }
        runImageAI("Removing background…") { s, _, st in
            try await ImageAI.removeBackground(layer: id, in: s, store: st, engine: .local)
        }
    }

    func selectSubject() {
        guard let id = selectedImageLayer else { flash("Select an image layer first"); return }
        do {
            if let r = try ImageAI.subjectRect(layer: id, in: scene, store: store, nodes: evaluate(at: 0)) {
                marquee = r.integral; aiPrompt = .fill
            } else {
                flash("No subject found in that picture")
            }
        } catch { flash("\(error)") }
    }

    func upscaleSelection(factor: Int = 2) {
        guard let id = selectedImageLayer else { flash("Select an image layer first"); return }
        guard let fal = falProvider else { needKey(falOnly: true); return }
        runImageAI("Upscaling ×\(factor)…") { s, _, st in
            try await ImageAI.upscale(layer: id, in: s, store: st, factor: factor, provider: fal)
        }
    }

    func expandSelection(prompt: String) {
        guard let id = selectedImageLayer else { flash("Select an image layer first"); return }
        guard let fal = falProvider else { needKey(falOnly: true); return }
        let (l, t, r, b) = expandSides(id)
        guard l + t + r + b > 0 else { flash("The picture already has the canvas's shape"); return }
        runImageAI("Expanding…") { s, _, st in
            try await ImageAI.expand(
                layer: id, in: s, store: st, left: l, top: t, right: r, bottom: b, prompt: prompt, provider: fal)
        }
    }

    func expandSides(_ id: String) -> (Int, Int, Int, Int) {
        guard let n = scene.node(id), case .value(let v)? = n.props["src"], let src = v.string,
            let img = try? ImageData.load(AssetPath.url(src, assets: assets))
        else { return (0, 0, 0, 0) }
        let target = canvasSize.width / max(canvasSize.height, 1)
        let w = CGFloat(img.width), h = CGFloat(img.height)
        if w / h < target - 0.01 {
            let add = Int((h * target - w).rounded()); return (add / 2, 0, add - add / 2, 0)
        } else if w / h > target + 0.01 {
            let add = Int((w / target - h).rounded()); return (0, add / 2, 0, add - add / 2)
        }
        return (0, 0, 0, 0)
    }

    func generativeFill(prompt: String) {
        guard let rect = marquee else { flash("Draw a marquee first (M)"); return }
        guard let fal = falProvider else { needKey(falOnly: true); return }
        let above = selection
        runImageAI("Generative fill…") { s, p, st in
            try await ImageAI.fill(
                rect: rect, prompt: prompt, in: s, project: p, store: st, renderer: Renderer(), provider: fal,
                above: above)
        }
        marquee = nil
    }

    func generateImage(prompt: String) {
        guard let provider = imageProvider else { needKey(); return }
        let w = Int(canvasSize.width), h = Int(canvasSize.height)
        runImageAI("Generating…") { s, p, st in
            try await ImageAI.generate(
                prompt: prompt, width: w, height: h, in: s, project: p, store: st, provider: provider, place: true)
        }
    }

    func needKey(falOnly: Bool = false) {
        flash(
            falOnly
                ? "This tool needs a fal.ai key — Settings ▸ Chat & AI ▸ Image generation"
                : "Image generation needs an Alibaba Token Plan or fal.ai key — Settings ▸ Chat & AI ▸ Image generation"
        )
        (NSApp.delegate as? AppDelegate)?.showSettings(tab: "AI")
    }
}

struct AIContextBar: View {
    let doc: EditorDocument
    @State private var prompt = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(UI.accent)
            if let kind = doc.aiPrompt {
                TextField(placeholder(kind), text: $prompt)
                    .textFieldStyle(.plain).font(UI.font).frame(minWidth: 220, idealWidth: 320, maxWidth: 380)
                    .focused($focused)
                    .onSubmit { submit(kind) }
                    .onAppear { focused = true }
                if kind == .generate { ImageModelPicker() }
                let empty = kind != .expand && prompt.trimmingCharacters(in: .whitespaces).isEmpty
                Button {
                    submit(kind)
                } label: {
                    Text(kind == .fill ? "Fill" : kind == .expand ? "Expand" : "Generate")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(UI.onAccent)
                        .padding(.horizontal, 11).frame(height: 24)
                        .background(Capsule().fill(UI.accent))
                        .contentShape(Capsule())
                        .fixedSize()
                }
                .buttonStyle(.plain).cursor(.pointingHand).disabled(empty).opacity(empty ? 0.45 : 1)
                .animation(UI.fade, value: empty)
                .help("Run it (Return)")
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain).cursor(.pointingHand).foregroundStyle(UI.dim).help("Close (Esc)")
            } else {
                if doc.selectedImageLayer != nil {
                    action("Remove background", "person.crop.rectangle", "⌥⌘B") { doc.removeBackground() }
                    action("Select subject", "viewfinder", "W") { doc.selectSubject() }
                    action("Expand", "arrow.up.left.and.arrow.down.right", nil, need: .fal) { doc.aiPrompt = .expand }
                    action("Upscale ×2", "plus.magnifyingglass", nil, need: .fal) { doc.upscaleSelection() }
                    Hairline(vertical: true).frame(height: 16)
                }
                if doc.marquee != nil {
                    action("Generative fill", "wand.and.stars", "⇧⌘F", need: .fal) { doc.aiPrompt = .fill }
                }
                action("Generate image", "photo.badge.plus", "⌘K", need: .imageGen) { doc.aiPrompt = .generate }
            }
            if let b = doc.busy {
                ProgressView().controlSize(.small).scaleEffect(0.6); Text(b).font(UI.small).foregroundStyle(UI.dim)
            }
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(Capsule().fill(UI.panel.opacity(0.97)))
        .overlay(Capsule().stroke(UI.border))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .onChange(of: doc.aiPrompt) { _, k in if k != nil { focused = true } }
        .onExitCommand { close() }
    }

    private func placeholder(_ k: AIPromptKind) -> String {
        switch k {
        case .generate: "Describe a picture to add (no text — use text layers)…"
        case .fill: "What should be in the selection? (empty area: “remove it”)…"
        case .expand: "Optional: what the extended area shows…"
        }
    }

    private func submit(_ k: AIPromptKind) {
        let p = prompt.trimmingCharacters(in: .whitespaces)
        switch k {
        case .generate: doc.generateImage(prompt: p)
        case .fill: doc.generativeFill(prompt: p)
        case .expand: doc.expandSelection(prompt: p)
        }
        close()
    }

    private func close() { prompt = ""; doc.aiPrompt = nil; focused = false }

    private enum Requirement { case none, imageGen, fal }

    private func action(
        _ title: String, _ symbol: String, _ key: String?, need: Requirement = .none, _ run: @escaping () -> Void
    ) -> some View {
        let locked = (need == .fal && !doc.hasFal) || (need == .imageGen && !doc.hasImageGen)
        let helpNote: String
        switch need {
        case .fal where locked: helpNote = " — needs a fal.ai key (Settings ▸ Chat & AI)"
        case .imageGen where locked: helpNote = " — needs an Alibaba Token Plan or fal.ai key (Settings ▸ Chat & AI)"
        default: helpNote = ""
        }
        return Button(action: { locked ? doc.needKey(falOnly: need == .fal) : run() }) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11))
                Text(title).font(UI.small)
                if locked { Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(UI.faint) }
            }
            .foregroundStyle(locked ? UI.dim : UI.text).padding(.horizontal, 7).frame(height: 26).hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand).disabled(doc.busy != nil)
        .help(title + (key.map { " (\($0))" } ?? "") + helpNote)
    }
}

struct MarqueeOverlay: View {
    let rect: CGRect
    let scale: CGFloat
    @State private var phase: CGFloat = 0

    var body: some View {
        let r = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        ZStack {
            Path(r).stroke(Color.black, style: StrokeStyle(lineWidth: 1))
            Path(r).stroke(Color.white, style: StrokeStyle(lineWidth: 1, dash: [4, 4], dashPhase: phase))
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.linear(duration: 0.6).repeatForever(autoreverses: false)) { phase = 8 } }
    }
}
