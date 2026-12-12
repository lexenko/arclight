import AppKit
import ArclightCore
import SwiftUI
import UniformTypeIdentifiers

/// The message box: Return sends, ⇧Return or ⌥Return adds a line, Esc stops a running reply. It grows with the text
/// up to about ten lines, then scrolls. Files come in from the paperclip, by pasting or by dropping them on the chat.
struct ChatInput: View {
    @Bindable var chat: ChatController
    @State private var height: CGFloat = ChatTextView.minHeight
    @State private var focused = false
    @Environment(\.chatVisible) private var visible

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let note = chat.composerNote {
                Label(note, systemImage: "exclamationmark.triangle.fill").font(UI.small).foregroundStyle(UI.warning)
                    .fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            if !chat.queue.isEmpty {
                ChatQueue(chat: chat).transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !chat.pending.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(chat.pending) { a in
                            AttachmentChip(attachment: a) { chat.remove(a) }
                        }
                    }
                }
            }
            VStack(spacing: 0) {
                ChatTextView(
                    text: $chat.draft, height: $height, focused: $focused, enabled: chat.hasCredentials,
                    visible: visible, submit: { chat.send() },
                    escape: {
                        guard chat.running else { return false }
                        chat.stop()
                        return true
                    },
                    files: { chat.attach(files: $0) },
                    image: { chat.attach(image: $0) }
                )
                .frame(height: height)
                .overlay(alignment: .topLeading) {
                    if chat.draft.isEmpty {
                        Text(placeholder).font(UI.font).foregroundStyle(UI.faint)
                            .padding(.leading, ChatTextView.inset.width + 5).padding(.top, ChatTextView.inset.height)
                            .allowsHitTesting(false)
                    }
                }
                HStack(spacing: 2) {
                    ChatBrainMenu()
                        .layoutPriority(1)
                    ChatModelMenu()
                        .layoutPriority(0.5)
                    Spacer(minLength: 4)
                    Group {
                        IconButton(symbol: "paperclip", help: "Attach images or files (or paste / drop them)") {
                            pickFiles()
                        }
                        .disabled(!chat.hasCredentials)
                        IconButton(symbol: "camera.viewfinder", help: "Attach the frame the viewer shows now") {
                            chat.attachFrame()
                        }
                        .disabled(!chat.hasCredentials)
                        if chat.running {
                            // Something typed: Return queues it for when the AI is done. Stop stays beside it.
                            if chat.canSend {
                                IconButton(
                                    symbol: "text.line.last.and.arrowtriangle.forward",
                                    help: "Queue: sent when the AI finishes (Return)", active: true
                                ) { chat.send() }
                            }
                            Button {
                                chat.stop()
                            } label: {
                                Group {
                                    if chat.stopping {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                                    }
                                }
                                .foregroundStyle(UI.text)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(UI.raised))
                                .overlay(Circle().strokeBorder(UI.border, lineWidth: 1))
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain).cursor(.pointingHand).disabled(chat.stopping).help("Stop the AI (Esc)")
                        } else {
                            Button {
                                chat.send()
                            } label: {
                                Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(chat.canSend ? UI.onAccent : UI.faint)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(chat.canSend ? UI.accent : UI.raised))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain).cursor(.pointingHand).disabled(!chat.canSend).help("Send (Return)")
                        }
                    }
                    .fixedSize()
                    .layoutPriority(3)
                }
                .padding(.horizontal, 7).padding(.bottom, 7)
            }
            .padding(.top, 3)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(UI.field))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(focused ? UI.accent.opacity(0.55) : UI.fieldBorder, lineWidth: 1)
                    .animation(UI.fade, value: focused)
            )
            .shadow(color: .black.opacity(UI.isDark ? 0.16 : 0.05), radius: 4, y: 2)
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 12)
    }

    private var placeholder: String {
        guard chat.hasCredentials else { return "Add an API key in Settings first" }
        if chat.running { return "Write the next message — it is sent when the AI finishes…" }
        return chat.transcript.pendingChoice != nil ? "Or answer in your own words…" : "Ask the AI…"
    }

    private func pickFiles() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.prompt = "Attach"
        p.message = "Images and PDFs are shown to the AI; text files are read; other files can be imported."
        guard p.runModal() == .OK else { return }
        chat.attach(files: p.urls)
    }
}

private struct ChatVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Whether the chat is the visible tab of its panel (the field only takes the keyboard then).
    var chatVisible: Bool {
        get { self[ChatVisibleKey.self] }
        set { self[ChatVisibleKey.self] = newValue }
    }
}

/// A file waiting to be sent: its thumbnail or icon, name, and a remove button.
struct AttachmentChip: View {
    let attachment: ChatAttachment
    var remove: (() -> Void)?
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            AttachmentThumb(attachment: attachment, side: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(attachment.name).font(UI.small).foregroundStyle(UI.text).lineLimit(1).truncationMode(.middle)
                Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.size), countStyle: .file))
                    .font(.system(size: 9.5)).foregroundStyle(UI.faint)
            }
            .frame(maxWidth: 130, alignment: .leading)
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(UI.dim)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(hover ? UI.hover : .clear))
                }
                .buttonStyle(.plain).cursor(.pointingHand).help("Remove").onHover { hover = $0 }
            }
        }
        .padding(.leading, 4).padding(.trailing, remove == nil ? 8 : 4).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(UI.raised))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.border))
        .help(attachment.path)
    }
}

/// An attachment's picture: the image itself, or the file's icon.
struct AttachmentThumb: View {
    let attachment: ChatAttachment
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable()
                    .aspectRatio(contentMode: attachment.kind == .image ? .fill : .fit)
            } else {
                Color.clear
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: attachment.id) { image = Self.load(attachment, side: side) }
    }

    static func load(_ a: ChatAttachment, side: CGFloat) -> NSImage? {
        if a.kind == .image, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a.path) as CFURL, nil) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(side * 3),
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        return NSWorkspace.shared.icon(forFile: a.path)
    }
}

/// A plain-text editor that grows with its text and scrolls past `maxHeight`.
struct ChatTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    var enabled: Bool
    /// The field takes the keyboard when it is shown (and gives it back when hidden), never while hidden: a hidden
    /// field holding focus swallowed Space and every one-key shortcut.
    var visible = true
    var submit: () -> Void
    /// True when it handled the key.
    var escape: () -> Bool
    var files: ([URL]) -> Void
    var image: (Data) -> Void

    static let inset = NSSize(width: 6, height: 7)
    static let lineHeight: CGFloat = 16
    static var minHeight: CGFloat { lineHeight + inset.height * 2 }
    static var maxHeight: CGFloat { lineHeight * 10 + inset.height * 2 }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let tv = ChatNSTextView()
        tv.autoresizingMask = [.width]
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.font = NSFont.systemFont(ofSize: 12.5)
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.textContainerInset = Self.inset
        tv.string = text
        tv.delegate = context.coordinator
        tv.owner = context.coordinator
        tv.registerForDraggedTypes([.fileURL, .png, .tiff])
        Self.applyTheme(tv)
        context.coordinator.observeTheme(tv)
        scroll.documentView = tv
        // The box's width settles after layout (and changes when the panel is resized): measure again then.
        // Measuring before it has a width wrapped every letter onto its own line and the box jumped to full height.
        tv.postsFrameChangedNotifications = true
        context.coordinator.observeWidth(tv)
        context.coordinator.wasVisible = visible
        DispatchQueue.main.async {
            if visible { tv.window?.makeFirstResponder(tv) }
            context.coordinator.measure(tv)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? ChatNSTextView else { return }
        if tv.string != text {
            tv.string = text
            tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            context.coordinator.measure(tv)
        }
        if tv.isEditable != enabled { tv.isEditable = enabled }
        if visible != context.coordinator.wasVisible {
            context.coordinator.wasVisible = visible
            DispatchQueue.main.async {
                guard let w = tv.window else { return }
                if visible { w.makeFirstResponder(tv) } else if w.firstResponder === tv { w.makeFirstResponder(nil) }
            }
        }
    }

    static func applyTheme(_ tv: NSTextView) {
        let c = NSColor(UI.text)
        if tv.textColor != c { tv.textColor = c }
        if tv.insertionPointColor != c { tv.insertionPointColor = c }
        tv.typingAttributes[.foregroundColor] = c
        tv.typingAttributes[.font] = NSFont.systemFont(ofSize: 12.5)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatTextView
        private var themeToken: NSObjectProtocol?
        init(_ p: ChatTextView) { parent = p }
        private var frameToken: NSObjectProtocol?
        private var lastWidth: CGFloat = 0
        var wasVisible = true
        deinit {
            if let t = themeToken { NotificationCenter.default.removeObserver(t) }
            if let t = frameToken { NotificationCenter.default.removeObserver(t) }
        }

        func observeWidth(_ tv: NSTextView) {
            frameToken = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: tv, queue: .main
            ) { [weak self, weak tv] _ in
                guard let self, let tv, abs(tv.frame.width - self.lastWidth) > 0.5 else { return }
                self.lastWidth = tv.frame.width
                self.measure(tv)
            }
        }

        func observeTheme(_ tv: NSTextView) {
            themeToken = NotificationCenter.default.addObserver(forName: .appThemeChanged, object: nil, queue: .main) {
                [weak tv] _ in
                if let tv { ChatTextView.applyTheme(tv) }
            }
        }

        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
            measure(tv)
        }

        /// The focus ring follows the keyboard focus itself (editing only begins with the first key).
        func focusChanged(_ on: Bool) { DispatchQueue.main.async { self.parent.focused = on } }

        /// Sizes the box to the text: one line at least, ten at most (then it scrolls).
        func measure(_ tv: NSTextView) {
            guard let lm = tv.layoutManager, let tc = tv.textContainer else { return }
            // No real width yet: keep one line (empty) or the current height rather than a wrapped-per-letter one.
            guard tv.frame.width > 40, tc.size.width > 20 else {
                if tv.string.isEmpty, abs(parent.height - ChatTextView.minHeight) > 0.5 {
                    parent.height = ChatTextView.minHeight
                }
                return
            }
            lm.ensureLayout(for: tc)
            let used = lm.usedRect(for: tc).height + tv.textContainerInset.height * 2
            let h = min(max(ceil(used), ChatTextView.minHeight), ChatTextView.maxHeight)
            if abs(h - parent.height) > 0.5 { parent.height = h }
            tv.scrollRangeToVisible(tv.selectedRange())
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertNewline(_:)):
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                if mods.contains(.shift) || mods.contains(.option) {
                    tv.insertNewlineIgnoringFieldEditor(nil)
                } else if !tv.hasMarkedText() {
                    parent.submit()
                }
                return true
            case #selector(NSResponder.insertLineBreak(_:)),
                #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                tv.insertNewlineIgnoringFieldEditor(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.escape()
            default:
                return false
            }
        }

        /// Files or an image on a pasteboard (paste or drop): attached. False when there's nothing to attach.
        func take(_ pb: NSPasteboard) -> Bool {
            let urls =
                (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            if !urls.isEmpty {
                parent.files(urls)
                return true
            }
            if let png = Self.png(pb) {
                parent.image(png)
                return true
            }
            return false
        }

        static func png(_ pb: NSPasteboard) -> Data? {
            if let d = pb.data(forType: .png) { return d }
            guard let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .png, properties: [:])
        }
    }
}

/// Pasting or dropping files or images attaches them instead of inserting their paths.
final class ChatNSTextView: NSTextView {
    weak var owner: ChatTextView.Coordinator?

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { owner?.focusChanged(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { owner?.focusChanged(false) }
        return ok
    }

    override func paste(_ sender: Any?) {
        if owner?.take(.general) == true { return }
        pasteAsPlainText(sender)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .png, .tiff] + super.readablePasteboardTypes
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.hasFiles(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.hasFiles(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if Self.hasFiles(sender.draggingPasteboard), owner?.take(sender.draggingPasteboard) == true { return true }
        return super.performDragOperation(sender)
    }

    static func hasFiles(_ pb: NSPasteboard) -> Bool {
        pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || pb.data(forType: .png) != nil || pb.data(forType: .tiff) != nil
    }
}

/// Messages written while the AI was working, above the field: they go out together when the turn ends.
private struct ChatQueue: View {
    @Bindable var chat: ChatController

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("QUEUED").font(.system(size: 9.5, weight: .semibold)).tracking(0.5).foregroundStyle(UI.faint)
                Spacer()
                if chat.running {
                    Button("Send now") { chat.sendQueuedNow() }
                        .buttonStyle(.plain).font(UI.small).foregroundStyle(UI.accent).cursor(.pointingHand)
                        .help("Stop what the AI is doing and send this right away")
                }
            }
            ForEach(chat.queue) { q in
                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 9)).foregroundStyle(UI.faint)
                    Text(q.text.isEmpty ? "\(q.files.count) file\(q.files.count == 1 ? "" : "s")" : q.text)
                        .font(UI.small).foregroundStyle(UI.label2).lineLimit(1).truncationMode(.tail)
                    if !q.text.isEmpty, !q.files.isEmpty {
                        Image(systemName: "paperclip").font(.system(size: 9)).foregroundStyle(UI.faint)
                    }
                    Spacer(minLength: 0)
                    IconButton(symbol: "pencil", help: "Change it (back into the field)") { chat.edit(queued: q) }
                    IconButton(symbol: "xmark", help: "Remove") { chat.remove(queued: q) }
                }
                .padding(.leading, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(UI.raised))
            }
        }
    }
}

/// The composer's custom model & effort controls: stationary Arclight popovers using `HeaderChip`, `OptionRow`,
/// provider filter chips, and `EffortSlider`.
struct ChatBrainMenu: View {
    @State private var backend = ChatSettings.backend
    @State private var model = ChatSettings.model
    @State private var hermesModel = ChatSettings.hermesModel
    @State private var hermesPath = ChatSettings.hermesPath
    @State private var hermesCatalog = HermesModelCatalog.Snapshot()
    @State private var loadingHermes = false
    @State private var filter = ""
    @State private var providerFilter: String?
    @State private var modelPopover = PopoverToggle()
    @State private var effort = ChatSettings.effort
    @State private var effortPopover = PopoverToggle()
    @Namespace private var providerNS

    private var modelDisplayName: String {
        if backend == .hermes {
            let active = hermesModel.isEmpty ? hermesCatalog.current : hermesModel
            return active.map(HermesModelOption.shortId) ?? "Hermes"
        }
        return model.label
    }

    private var providers: [String] {
        var order: [String] = []
        for m in hermesCatalog.models {
            let p = m.provider.isEmpty ? "Other" : m.provider
            if !order.contains(p) { order.append(p) }
        }
        let activeId = hermesModel.isEmpty ? (hermesCatalog.current ?? "") : hermesModel
        if let activeProvider = hermesCatalog.models.first(where: { $0.id == activeId })?.provider,
            !activeProvider.isEmpty, let idx = order.firstIndex(of: activeProvider), idx > 0
        {
            order.remove(at: idx)
            order.insert(activeProvider, at: 0)
        }
        return order
    }

    private var filteredHermesModels: [HermesModelOption] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return hermesCatalog.models.filter { m in
            if let pf = providerFilter {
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
        HStack(spacing: 2) {
            modelButton
                .layoutPriority(1)
            effortButton
                .fixedSize()
                .layoutPriority(2)
        }
        .onAppear { if backend == .hermes { loadHermesModels() } }
        .onReceive(NotificationCenter.default.publisher(for: ChatSettingsChange.name)) { _ in
            let backendChanged = backend != ChatSettings.backend || hermesPath != ChatSettings.hermesPath
            backend = ChatSettings.backend
            model = ChatSettings.model
            hermesModel = ChatSettings.hermesModel
            hermesPath = ChatSettings.hermesPath
            effort = ChatSettings.effort
            if backend == .hermes, backendChanged || hermesCatalog.models.isEmpty { loadHermesModels() }
        }
    }

    private var modelButton: some View {
        HeaderChip(active: modelPopover.isPresented, action: { modelPopover.toggle() }) {
            HStack(spacing: 4) {
                if backend == .cli || backend == .hermes {
                    Image(systemName: "terminal").font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(UI.dim)
                }
                Text(modelDisplayName).font(.system(size: 11.5, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(UI.faint)
                    .rotationEffect(.degrees(modelPopover.isPresented ? 180 : 0))
            }
            .frame(maxWidth: 145, alignment: .leading)
        }
        .frame(minWidth: 52, alignment: .leading)
        .help(backend == .hermes ? "Chat model: \(modelDisplayName) (Hermes)" : "Chat model: \(modelDisplayName)")
        .fastPopover(isPresented: $modelPopover.presented, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                if backend == .hermes {
                    HStack(spacing: 6) {
                        SmallCapsLabel("Hermes Model")
                        Spacer()
                        if loadingHermes {
                            ProgressView().controlSize(.mini)
                        } else {
                            IconButton(symbol: "arrow.clockwise", help: "Reload Hermes models") {
                                loadHermesModels(force: true)
                            }
                        }
                    }
                    ThemedTextField(placeholder: "Filter models…", text: $filter)
                    if providers.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ProviderChip(title: "All", on: providerFilter == nil, namespace: providerNS) {
                                    providerFilter = nil
                                }
                                ForEach(providers, id: \.self) { p in
                                    ProviderChip(
                                        title: shortProvider(p), on: providerFilter == p, namespace: providerNS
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
                                hermesCatalog.current.map { "Default: \(HermesModelOption.shortId($0))" }
                                ?? "From ~/.hermes/config.yaml"
                            OptionRow(title: "Hermes default", detail: defDetail, on: hermesModel.isEmpty) {
                                ChatSettings.hermesModel = ""; hermesModel = ""; ChatSettingsChange.post()
                                modelPopover.dismiss()
                            }
                            ForEach(filteredHermesModels) { m in
                                OptionRow(
                                    title: m.shortName,
                                    detail: m.provider.isEmpty ? m.id : m.provider,
                                    on: hermesModel == m.id
                                ) {
                                    ChatSettings.hermesModel = m.id; hermesModel = m.id; ChatSettingsChange.post()
                                    modelPopover.dismiss()
                                }
                            }
                            if !loadingHermes, filteredHermesModels.isEmpty {
                                Text(
                                    hermesCatalog.models.isEmpty
                                        ? "No models found. Check Hermes in Settings ▸ AI."
                                        : "No matching models."
                                )
                                .font(UI.small).foregroundStyle(UI.dim).padding(.vertical, 8).padding(.horizontal, 6)
                            }
                        }
                    }
                    .frame(height: 220)
                    HStack {
                        Spacer()
                        Button("AI settings…") { modelPopover.dismiss(); ChatSettingsLink.open() }
                            .buttonStyle(HoverButtonStyle(name: "open ai settings", height: 22))
                    }
                } else {
                    SmallCapsLabel("Model")
                    ForEach(ChatModel.allCases, id: \.self) { m in
                        OptionRow(title: m.label, detail: Self.detail(m), on: m == model) {
                            ChatSettings.model = m; model = m; ChatSettingsChange.post()
                            modelPopover.dismiss()
                        }
                    }
                }
            }
            .popoverChrome(width: backend == .hermes ? 310 : 250)
            .onAppear {
                if backend == .hermes { loadHermesModels() }
                if providerFilter == nil, let active = providers.first, providers.count > 1, filter.isEmpty {
                    providerFilter = active
                }
            }
            .onDisappear { filter = "" }
        }
    }

    private func shortProvider(_ p: String) -> String {
        p.replacingOccurrences(of: " (Token Plan)", with: "")
    }

    /// Compact, never-truncating effort trigger opening a stationary popover anchored to `.topLeading`.
    private var effortButton: some View {
        HeaderChip(active: effortPopover.isPresented, action: { effortPopover.toggle() }) {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(UI.dim)
                Text(effort.label).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                    .foregroundStyle(UI.faint)
                    .rotationEffect(.degrees(effortPopover.isPresented ? 180 : 0))
            }
        }
        .help("Thinking effort: \(effort.label)")
        .fastPopover(isPresented: $effortPopover.presented, edge: .top, align: .leading) {
            VStack(alignment: .leading, spacing: 6) {
                SmallCapsLabel("Thinking effort")
                EffortSlider(selected: effort) { e in
                    effort = e
                    ChatSettings.effort = e
                }
            }
            .popoverChrome(width: 244)
            .onDisappear { ChatSettingsChange.post() }
        }
    }

    private func loadHermesModels(force: Bool = false) {
        let custom = ChatSettings.hermesPath
        Task.detached {
            guard let exe = CLILocator.locateHermes(custom: custom) else { return }
            if !force, let cached = HermesModelCatalog.cached(for: exe) {
                await MainActor.run { hermesCatalog = cached }
                return
            }
            await MainActor.run { loadingHermes = true }
            let snap = await HermesModelCatalog.fetch(executable: exe, force: force)
            await MainActor.run {
                hermesCatalog = snap
                loadingHermes = false
            }
        }
    }

    private static func detail(_ m: ChatModel) -> String {
        switch m {
        case .opus: return "Best results, slower"
        case .sonnet: return "Fast and capable"
        case .haiku: return "Fastest, for small edits"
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
