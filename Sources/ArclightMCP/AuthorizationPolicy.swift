import ArclightCore
import CoreFoundation
import Foundation

/// A new decision for each invocation. No authority comes from tool arguments or client identity.
struct AuthorizationPolicy: Sendable {
    enum Capability: String, Sendable {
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
    }
    var approve: @Sendable (Request) -> Bool = { _ in false }
    static let interactive = AuthorizationPolicy(approve: { nativeApproval($0) })

    static func editor(_ url: URL) -> Self {
        Self(approve: { request in
            let cost =
                request.capability == .paid ? "This sends data to fal.ai and charges the configured account. " : ""
            return EditorApproval.ask(
                project: url, title: request.capability.rawValue,
                detail: cost + request.operation + " · " + request.detail + " · " + request.project)
                ?? nativeApproval(request)
        })
    }

    func externalFile(_ file: URL, in store: ProjectStore, writing: Bool = false) throws -> URL {
        let resolved = URL(fileURLWithPath: PathGuard.resolvedPath(file))
        if !PathGuard.isInside(resolved, root: store.url) {
            try authorize(
                .init(
                    capability: writing ? .write : .read, operation: writing ? "Export" : "Read file",
                    detail: resolved.path, project: store.url.lastPathComponent))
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
