import AppKit
import ArclightCore
import SwiftUI

struct ChatInput: View {
    @Bindable var chat: ChatController
    let canCompose: Bool
    let sound: Bool
    var focusRequest = 0
    @State private var attaching = false
    @State private var options = false
    @State private var models = false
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
            if !chat.annotations.isEmpty {
                CommentAttachments(chat: chat).transition(Motion.row)
            }
            if !chat.pending.isEmpty { pendingStrip }
            if !canCompose && !chat.running && !chat.transcript.items.isEmpty {
                HStack {
                    HarnessMenu(selected: chat.kind)
                    Spacer(minLength: 4)
                    Button("Connect to send") { ChatSettingsLink.open() }
                        .buttonStyle(PillButtonStyle(primary: true, compact: true))
                        .help("Open Chat & AI settings")
                }
            }
            if canCompose || chat.running || !chat.draft.isEmpty { composerBox }
        }
        .animation(Motion.animation(UI.snappy), value: chat.annotations.map(\.id))
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 12)
    }

    private var pendingStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chat.pending) { a in
                    AttachmentChip(attachment: a) { chat.remove(a) }
                }
            }
        }
    }

    private var composerBox: some View {
        VStack(spacing: 0) {
            ChatTextView(
                text: $chat.draft, height: $height, focused: $focused, enabled: canCompose,
                visible: visible, replying: chat.replyingToChoice,
                label: chat.replyingToChoice ? "Reply to choice" : "Chat message", focusRequest: focusRequest,
                submit: { chat.send() },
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
                    Text(placeholder).font(.system(size: ChatTextView.fontSize)).foregroundStyle(UI.dim)
                        .padding(.leading, ChatTextView.inset.width + 5).padding(.top, ChatTextView.inset.height)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            composerToolbar
        }
        .padding(.top, 2)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(UI.raised))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(focused ? UI.focus.opacity(0.55) : UI.border, lineWidth: 1)
                .animation(Motion.animation(UI.fade), value: focused)
        )
    }

    private var showsQueue: Bool { chat.running && chat.canSend && canCompose }

    private var composerToolbar: some View {
        HStack(spacing: 3) {
            IconButton(symbol: "plus", help: "Attach a file or frame, or choose image and 3D models", active: attaching)
            {
                models = false
                attaching.toggle()
            }
            .accessibilityLabel("Attachments and media models")
            .fastPopover(isPresented: $attaching, edge: .top, align: .leading) {
                if models {
                    VStack(alignment: .leading, spacing: 8) {
                        PopoverMenuRow(title: "Attachments", symbol: "chevron.left") { models = false }
                        ChatModelPicker { attaching = false }
                    }.popoverChrome(width: 330)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        PopoverMenuRow(title: "Attach files…", symbol: "paperclip", disabled: !canCompose) {
                            attaching = false
                            pickFiles()
                        }
                        PopoverMenuRow(
                            title: "Attach current frame", symbol: "camera.viewfinder", disabled: !canCompose
                        ) {
                            attaching = false
                            chat.attachFrame()
                        }
                        PopoverMenuDivider()
                        PopoverMenuRow(title: "Image and 3D models", symbol: "photo.stack", hasSubmenu: true) {
                            models = true
                        }
                    }.padding(6).frame(width: 232)
                }
            }
            ChatBrainMenu()
            HeaderChip(active: options, action: { options.toggle() }) {
                HStack(spacing: 5) {
                    if !showsQueue {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .medium))
                    }
                    Text("Options").font(UI.small)
                }
            }
            .fixedSize().help(optionsHelp)
            .accessibilityLabel("Chat options")
            .accessibilityValue(optionsHelp)
            .fastPopover(isPresented: $options, edge: .top, align: .trailing) {
                ChatOptions(chat: chat) { options = false }
            }
            actionButton.fixedSize().layoutPriority(3)
        }
        .padding(.horizontal, 8).padding(.top, 2).padding(.bottom, 8)
    }

    private var optionsHelp: String {
        let mode = chat.firstCut ? "Make it for me" : "Step by step"
        return chat.kind == .codex ? "\(mode) · Chat options and review permissions" : "\(mode) · Chat options"
    }

    @ViewBuilder
    private var actionButton: some View {
        if chat.running {
            if showsQueue {
                IconButton(
                    symbol: "text.line.last.and.arrowtriangle.forward",
                    help: "Queue: sent when the AI finishes (Return)", active: true
                ) { chat.send() }
                .accessibilityLabel("Queue message")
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
                .frame(width: 28, height: 28)
                .background(Circle().fill(UI.raised))
                .overlay(Circle().strokeBorder(UI.border, lineWidth: 1))
                .contentShape(Circle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).disabled(chat.stopping).help("Stop the AI (Esc)")
            .accessibilityLabel(chat.stopping ? "Stopping response" : "Stop response")
        } else {
            Button {
                chat.send()
            } label: {
                Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(chat.canSend && canCompose ? UI.onAccent : UI.faint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(chat.canSend && canCompose ? UI.accent : UI.label2.opacity(0.09)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain).cursor(chat.canSend && canCompose ? .pointingHand : .arrow)
            .disabled(!chat.canSend || !canCompose).help("Send (Return)")
            .accessibilityLabel("Send message")
        }
    }

    private var placeholder: String {
        guard canCompose else { return "Set up your connection in Chat & AI settings" }
        if chat.running && !chat.waitingForChoice { return "Queue a follow-up…" }
        if chat.transcript.pendingChoice != nil {
            return chat.replyingToChoice ? "Answer in your own words…" : "Send a separate message…"
        }
        return sound ? "Describe a sound or an edit…" : "Describe a scene or an edit…"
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
    var chatVisible: Bool {
        get { self[ChatVisibleKey.self] }
        set { self[ChatVisibleKey.self] = newValue }
    }
}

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

private struct CommentAttachments: View {
    let chat: ChatController
    @Environment(\.notePresenter) private var notes

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chat.annotations) { entry in
                        HStack(spacing: 5) {
                            Button {
                                notes?.edit(chat, entry)
                            } label: {
                                HStack(spacing: 7) {
                                    if let sound = entry.soundRequest {
                                        Image(systemName: sound.action.symbol).foregroundStyle(UI.ai)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(sound.action.title).foregroundStyle(UI.text)
                                            Text(sound.interval).monospacedDigit().foregroundStyle(UI.label2)
                                        }.lineLimit(1)
                                    } else {
                                        Image(systemName: entry.isExcerpt ? "quote.opening" : "text.bubble.fill")
                                            .foregroundStyle(UI.ai)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.reference).foregroundStyle(UI.label2)
                                            Text(entry.note.isEmpty ? "Add a comment…" : entry.note)
                                                .foregroundStyle(entry.note.isEmpty ? UI.dim : UI.text)
                                        }.lineLimit(1).frame(maxWidth: 146, alignment: .leading)
                                    }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).cursor(.pointingHand)
                                .help(entry.reference + "\n" + entry.note + "\nClick to edit")
                            IconButton(symbol: "xmark", help: "Remove attachment") {
                                chat.annotations.removeAll { $0.id == entry.id }
                            }
                        }.font(UI.small).padding(.leading, 9).padding(.trailing, 4).frame(height: 44)
                            .background(UI.ai.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(UI.ai.opacity(0.3)))
                            .id(entry.id).transition(
                                Motion.reduce ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                    }
                }
            }.frame(height: 44)
                .onChange(of: chat.annotations.last?.id, initial: true) { _, id in
                    if let id { withMotion(Motion.snappy) { reader.scrollTo(id, anchor: .trailing) } }
                }
        }
    }
}
