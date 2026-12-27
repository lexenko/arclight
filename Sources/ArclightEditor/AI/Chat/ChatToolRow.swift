import ArclightCore
import SwiftUI

extension EnvironmentValues {
    @Entry var quoteChat: ChatController? = nil
    @Entry var chatProject: URL? = nil
}

struct ChatToolRow: View {
    @Environment(\.chatProject) private var project
    let item: ChatItem
    @State private var open = false

    var body: some View {
        let origin = ChatToolNames.origin(item)
        let img = ChatImageCache.image(item)
        let detail = ChatToolNames.detail(tool: item.tool ?? "", input: item.input)
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withMotion(Motion.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    status.frame(width: 12)
                    if origin == .editor {
                        LogoMark(height: 10).foregroundStyle(UI.ai).help("Arclight editor tool").accessibilityLabel(
                            "Arclight")
                    } else if origin == .skill {
                        Image(systemName: "book.closed.fill").foregroundStyle(UI.ai).help("Arclight skill")
                    }
                    Text(ChatToolNames.action(item, live: item.ok == nil))
                        .font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                    if let detail {
                        Text(detail).font(UI.small).foregroundStyle(UI.dim).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if let d = item.duration, d >= 0.1 {
                        Text(d < 10 ? String(format: "%.1fs", d) : "\(Int(d.rounded()))s")
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(UI.faint)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(UI.faint).rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 8).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(UI.raised))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand).help(open ? "Hide tool details" : "Show tool details")
            if let img, !open {
                ChatToolImage(image: img, title: imageTitle, maxHeight: 110)
                    .padding(.leading, 4)
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if let project, img == nil {
                        ForEach(Self.previews(item, project: project), id: \.self) { url in
                            if let preview = NSImage(contentsOf: url) {
                                ChatToolImage(image: preview, title: url.lastPathComponent, maxHeight: 180, file: url)
                            }
                        }
                    }
                    if let tool = item.tool, !tool.isEmpty {
                        Text(tool).font(UI.monoSmall).foregroundStyle(UI.faint)
                    }
                    if let input = item.input, !input.isEmpty, input != "{}" {
                        Text(input.count > 600 ? String(input.prefix(600)) + "…" : input).font(UI.monoSmall)
                            .foregroundStyle(UI.faint).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !item.text.isEmpty {
                        Text(Self.readableResult(item.text)).font(UI.monoSmall).foregroundStyle(UI.label2)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let img {
                        ChatToolImage(image: img, title: imageTitle, maxHeight: 200)
                    }
                }
                .padding(.leading, 18).transition(.opacity)
            }
        }
    }

    private var imageTitle: String {
        if ChatToolNames.plain(item.tool ?? "") == "render_frames",
            let line = Self.readableResult(item.text).split(whereSeparator: \.isNewline).first
        {
            return String(line.prefix(100))
        }
        return ChatToolNames.action(item, live: false)
    }

    /// Older chats saved the first 400 characters of a serialized result. There is
    /// no complete attachment to recover, but its leading caption can still be read.
    static func readableResult(_ text: String) -> String {
        guard text.hasPrefix(#"{"content":["#), text.hasSuffix("…"),
            text.contains(#""data":""#),
            text.contains(#""type":"image""#) || text.contains(#""type":"audio""#)
        else { return text }
        let payload = text.dropFirst(#"{"content":["#.count)
        if let boundary = payload.range(of: #"},{""#),
            let block = try? JSONDecoder().decode(JSONValue.self, from: Data(payload[...boundary.lowerBound].utf8)),
            let caption = block["text"]?.string, !caption.isEmpty
        {
            return caption
        }
        return text.contains(#""type":"image""#) ? "Image preview" : "Audio excerpt"
    }

    static func previews(_ item: ChatItem, project: URL) -> [URL] {
        let body = (item.text + "\n" + (item.input ?? "")).replacingOccurrences(of: "\\/", with: "/")
        let assets = project.appendingPathComponent("assets")
        var urls = [URL]()
        if item.text.hasPrefix("Codex image_gen → ") {
            let name = String(item.text.dropFirst("Codex image_gen → ".count))
            let url = assets.appendingPathComponent(name).resolvingSymlinksInPath()
            if PathGuard.isInside(url, root: assets), PathGuard.isInside(url, root: project),
                FileManager.default.isReadableFile(atPath: url.path)
            {
                urls.append(url)
            }
        }
        for match in body.matches(
            of: #/(?i)(?:assets\/|MEDIA:\s*|savedPath["':\s]+|["'])([^"\n'<>]+?\.(?:png|jpe?g|webp|heic))/#)
        {
            let path = String(match.1)
            let url =
                (path.hasPrefix("/")
                ? URL(fileURLWithPath: path)
                : (path.hasPrefix("assets/") ? project : assets).appendingPathComponent(path)).resolvingSymlinksInPath()
            guard PathGuard.isInside(url, root: project), PathGuard.isInside(url, root: assets),
                FileManager.default.isReadableFile(atPath: url.path),
                !urls.contains(url)
            else { continue }
            urls.append(url)
            if urls.count == 6 { break }
        }
        return urls
    }

    @ViewBuilder private var status: some View {
        switch item.ok {
        case nil: ProgressView().controlSize(.mini)
        case true?: Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.success)
        case false?: Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(UI.danger)
        }
    }
}

struct ChatThinkingRow: View {
    let item: ChatItem
    let live: Bool
    @State private var userOpen: Bool?
    @State private var pulse = false

    private var isOpen: Bool { userOpen ?? live }

    var body: some View {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withMotion(Motion.snappy) { userOpen = !isOpen }
            } label: {
                HStack(spacing: 4) {
                    if !text.isEmpty {
                        Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    Image(systemName: "brain").font(.system(size: 9))
                    Text(label).font(UI.small)
                }
                .foregroundStyle(UI.dim).opacity(live && pulse ? 0.45 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(text.isEmpty ? .arrow : .pointingHand)
            .disabled(text.isEmpty)
            .helpIfPresent(text.isEmpty ? "" : isOpen ? "Collapse thinking" : "Expand thinking")
            if isOpen, !text.isEmpty {
                if live {
                    ChatThinkingTail(text: text).padding(.leading, 13)
                } else {
                    Text(text).font(UI.small).foregroundStyle(UI.dim).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 13).transition(.opacity)
                }
            }
        }
        .onAppear {
            guard live, !Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onChange(of: live) { was, now in
            if !now {
                withAnimation(nil) { pulse = false }
                if was { withMotion(Motion.snappy) { userOpen = nil } }
            }
        }
    }

    private var label: String {
        if live { return "Thinking…" }
        guard let d = item.duration else { return "Thought" }
        return d < 1 ? "Thought briefly" : "Thought for \(Int(d.rounded()))s"
    }
}

struct ChatThinkingTail: View {
    let text: String
    var body: some View {
        Text(String(text.suffix(700))).font(UI.small).foregroundStyle(UI.faint)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: 64, alignment: .bottomLeading).clipped()
            .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
    }
}
