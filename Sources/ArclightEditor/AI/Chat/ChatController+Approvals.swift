import ArclightCore
import Foundation

extension ChatController {
    func revokeChatAudio() {
        firstCutPermissions.audioReview = false
        allowedListening = nil
        audioChatGrant = nil
        preparedAudio = nil
    }

    func activatePreparedAudio(for connection: BackendConnection) {
        defer { preparedAudio = nil }
        guard !stopping, kind == .codex, preparedAudio == connection, connection == .current(.codex),
            let codex = backend as? CodexChatBackend
        else { return }
        firstCutPermissions.audioReview = false
        audioChatGrant = codex.audioAuthor
    }

    static let allowImages = ChatApproval.Option(
        id: "allow_chat_images", name: "Allow images for this chat", kind: "allow_session")

    static let listeningLimit = 10
    static let allowListening = ChatApproval.Option(
        id: "allow_scene_listening", name: "Allow for this reply", kind: "allow_turn")

    static let allowChatAudio = ChatApproval.Option(
        id: "allow_chat_audio", name: "Allow audio for this chat", kind: "allow_session")

    private func verifiedAuthor(_ scope: ChatApproval.ListeningScope) -> UUID? {
        guard kind == .codex, let author = scope.author,
            author == (backend as? CodexChatBackend)?.audioAuthor
        else { return nil }
        return author
    }

    private var imageSession: String? {
        (backend as? CodexChatBackend)?.runningAuthorSession ?? transcript.cliSession
    }

    func presentEditorApproval(_ request: ChatApproval, reply: @escaping EditorApproval.Reply) {
        guard running, !stopping, transcript.pendingApproval == nil, approvalReply == nil else {
            reply(false)
            return
        }
        var card = request
        card.imageSession = nil
        card.listeningScope = nil
        var scope: ImageScope?
        if kind == .codex, let session = request.imageSession, session == imageSession {
            scope = ImageScope(chat: id, session: session)
            if allowedImages == scope || firstCutPermissions.generatedImages {
                reply(true)
                return
            }
            card.options.append(Self.allowImages)
        } else if let listening = request.listeningScope {
            if let author = verifiedAuthor(listening) {
                if audioChatGrant == author {
                    reply(true)
                    return
                }
                card.options.append(Self.allowChatAudio)
            }
            if kind == .codex, firstCutPermissions.audioReview {
                firstCutPermissions.audioReview = false
                allowedListening = (listening, Self.listeningLimit - 1)
                reply(true)
                return
            }
            if let grant = allowedListening, grant.scope == listening, grant.remaining > 0 {
                allowedListening = (listening, grant.remaining - 1)
                reply(true)
                return
            }
            card.options.append(Self.allowListening)
        }
        approvalReply = (card.id, reply, scope, request.listeningScope)
        replay([.approval(card)])
    }

    func resolve(_ approval: ChatApproval, option: ChatApproval.Option?) {
        guard running, transcript.pendingApproval?.id == approval.id else { return }
        transcript.resolveApproval(approval.id, option: option)
        if let pending = approvalReply, pending.id == approval.id {
            approvalReply = nil
            if option == Self.allowImages, let scope = pending.images, scope.chat == id,
                scope.session == imageSession, kind == .codex
            {
                allowedImages = scope
                pending.reply(true)
            } else if option == Self.allowChatAudio, let scope = pending.listening,
                let author = verifiedAuthor(scope), !stopping
            {
                allowedListening = nil
                audioChatGrant = author
                pending.reply(true)
            } else if option == Self.allowListening, let scope = pending.listening, !stopping {
                allowedListening = (scope, Self.listeningLimit - 1)
                pending.reply(true)
            } else {
                pending.reply(option?.id == "allow")
            }
        } else {
            backend?.resolveApproval(approval.id, option: option?.id)
        }
        revision += 1
        persist()
    }

    func prepareTurnPermissions() {
        if !firstCut || kind != .codex || !transcript.turns.isEmpty || transcript.cliSession != nil {
            firstCutPermissions = FirstCutPermissions()
        }
        allowedListening = nil
    }

    func installEditorApproval() {
        editorApproval = EditorApproval(project: project) { [weak self] card, reply in
            DispatchQueue.main.async {
                guard let self else { reply(false); return }
                self.presentEditorApproval(card, reply: reply)
            }
        }
    }

    func endTurnPermissions() {
        let pending = approvalReply
        approvalReply = nil
        editorApproval = nil
        firstCutPermissions = FirstCutPermissions()
        allowedListening = nil
        pending?.reply(false)
    }
}
