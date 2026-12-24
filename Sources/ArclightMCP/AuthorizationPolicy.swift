import ArclightCore
import CoreFoundation
import Foundation

/// A new decision for each invocation. No authority comes from tool arguments or client identity.
struct AuthorizationPolicy: Sendable {
    enum Capability: String, Sendable {
        case webpage = "Read this public page and share its text with the model?"
        case referenceUpload = "Allow upload of reference images?"
        case audioReview = "Allow upload of this audio excerpt for review?"
        case paid = "Allow a paid fal.ai request?"
        case read = "Allow access to an external file?"
        case write = "Allow export outside this project?"
        case delete = "Allow project content to be deleted?"
        case replace = "Allow asset replacement?"
    }
    struct Request: Equatable, Sendable {
        let capability: Capability
        let operation: String
        let detail: String
        let project: String
        var imageSession: String? = nil
        var listeningScope: ChatApproval.ListeningScope? = nil
    }
    var approve: @Sendable (Request) -> Bool = { _ in false }
    static let interactive = AuthorizationPolicy(approve: { nativeApproval($0) })

    static func editor(_ url: URL) -> Self {
        Self(approve: { request in
            let cost =
                request.capability == .paid ? "This sends data to fal.ai and charges the configured account. " : ""
            return EditorApproval.ask(
                project: url, title: request.capability.rawValue,
                detail: cost + request.operation + " · " + request.detail + " · " + request.project,
                imageSession: request.imageSession, listeningScope: request.listeningScope)
                ?? nativeApproval(request)
        })
    }

    // Only a real, directly generated PNG can be offered for a chat-scoped import grant.
    static func imageSession(for file: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let folder = file.deletingLastPathComponent()
        let session = folder.lastPathComponent
        let name = file.deletingPathExtension().lastPathComponent
        guard file.pathExtension == "png", name.hasPrefix("exec-"),
            UUID(uuidString: String(name.dropFirst(5))) != nil, UUID(uuidString: session) != nil,
            folder.deletingLastPathComponent().path == home.appendingPathComponent(".codex/generated_images").path,
            PathGuard.resolvedPath(file) == file.path,
            let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
            attrs[.type] as? FileAttributeType == .typeRegular, attrs[.referenceCount] as? Int == 1
        else { return nil }
        return session
    }

    func externalFile(_ file: URL, in store: ProjectStore, writing: Bool = false, importing: Bool = false) throws -> URL
    {
        let resolved = URL(fileURLWithPath: PathGuard.resolvedPath(file))
        if !PathGuard.isInside(resolved, root: store.url) {
            try authorize(
                .init(
                    capability: writing ? .write : .read, operation: writing ? "Export" : "Read file",
                    detail: resolved.path, project: store.url.lastPathComponent,
                    imageSession: importing && !writing ? Self.imageSession(for: file) : nil))
        }
        return resolved
    }

    func authorize(_ request: Request) throws {
        guard approve(request) else {
            throw ToolError("\(request.operation) was not approved. Do not retry without a new user request.")
        }
    }

    private static func nativeApproval(_ request: Request) -> Bool {
        // MCP runs in a separate stdio process, which may have no UI session.
        var response: CFOptionFlags = 0
        let notice =
            request.capability == .paid
            ? "Arclight will send data to fal.ai and charge your account. Actual cost depends on usage."
            : "An agent requested this action in Arclight."
        let message = """
            \(notice)

            Operation: \(request.operation)
            \(request.detail)
            Project: \(request.project)

            Approval applies only to this request.
            """
        let status = CFUserNotificationDisplayAlert(
            90, kCFUserNotificationCautionAlertLevel, nil, nil, nil,
            request.capability.rawValue as CFString, message as CFString,
            "Cancel" as CFString, "Allow Once" as CFString, nil, &response)
        return status == 0 && response == kCFUserNotificationAlternateResponse
    }
}
