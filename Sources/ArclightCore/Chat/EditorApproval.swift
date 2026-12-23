import CryptoKit
import Darwin
import Foundation

/// One local request per connection. Both peers must be the same Arclight executable.
/// No project file or model-controlled tool argument can grant permission.
public final class EditorApproval: @unchecked Sendable {
    public typealias Reply = @Sendable (Bool) -> Void
    private let listener: DispatchSourceRead
    private let path: String

    private static func location(_ project: URL) -> String {
        let key = SHA256.hash(data: Data(PathGuard.resolvedPath(project).utf8))
            .prefix(12).map { String(format: "%02x", $0) }.joined()
        return "/private/tmp/arclight-\(getuid())-\(key).sock"
    }

    private static func socketAt(_ path: String, listen: Bool) -> Int32? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let len = socklen_t(address.sun_len)
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                listen ? Darwin.bind(fd, $0, len) : Darwin.connect(fd, $0, len)
            }
        }
        guard status == 0 else { Darwin.close(fd); return nil }
        return fd
    }

    private static func trusted(_ fd: Int32) -> Bool {
        var pid: pid_t = 0, len = socklen_t(MemoryLayout<pid_t>.size)
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
            getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0, pid > 0
        else { return false }
        var peer = [CChar](repeating: 0, count: 4096), own = peer
        guard proc_pidpath(pid, &peer, 4096) > 0, proc_pidpath(getpid(), &own, 4096) > 0, peer == own else {
            return false
        }
        var yes: Int32 = 1
        return setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0
    }

    public init?(project: URL, show: @escaping @Sendable (ChatApproval, @escaping Reply) -> Void) {
        let path = Self.location(project)
        guard let fd = Self.socketAt(path, listen: true) else { return nil }
        guard chmod(path, 0o600) == 0, listen(fd, 4) == 0 else {
            Darwin.close(fd); unlink(path); return nil
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        self.path = path
        let source = DispatchSource.makeReadSource(
            fileDescriptor: fd, queue: DispatchQueue(label: "Arclight.approvals"))
        listener = source
        source.setCancelHandler { Darwin.close(fd) }
        source.setEventHandler {
            let connection = accept(fd, nil, nil)
            guard connection >= 0 else { return }
            _ = fcntl(connection, F_SETFD, FD_CLOEXEC)
            _ = fcntl(connection, F_SETFL, 0)
            guard Self.trusted(connection) else { Darwin.close(connection); return }
            var timeout = timeval(tv_sec: 3, tv_usec: 0)
            setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            var bytes = [UInt8](repeating: 0, count: 16384)
            let n = recv(connection, &bytes, bytes.count, MSG_WAITALL)
            guard n > 0, n < bytes.count,
                let card = try? JSONDecoder().decode(ChatApproval.self, from: Data(bytes.prefix(n)))
            else { Darwin.close(connection); return }
            let response = Response(connection)
            show(card) { response.send($0) }
        }
        source.resume()
    }

    private final class Response: @unchecked Sendable {
        private let lock = NSLock()
        private var fd: Int32
        init(_ fd: Int32) { self.fd = fd }
        deinit { send(false) }
        func send(_ allow: Bool) {
            lock.withLock {
                guard fd >= 0 else { return }
                var byte: UInt8 = allow ? 1 : 0
                _ = Darwin.send(fd, &byte, 1, 0)
                Darwin.close(fd); fd = -1
            }
        }
    }

    deinit { listener.cancel(); unlink(path) }

    /// nil means no editor is listening. Any protocol error after connection denies the request.
    public static func ask(
        project: URL, title: String, detail: String, imageSession: String? = nil,
        listeningScope: ChatApproval.ListeningScope? = nil
    ) -> Bool? {
        guard let fd = socketAt(location(project), listen: false) else { return nil }
        defer { Darwin.close(fd) }
        guard trusted(fd) else { return false }
        var card = ChatApproval(
            id: "native-" + UUID().uuidString, tool: title, detail: detail,
            options: [
                .init(id: "deny", name: "Cancel", kind: "reject_once"),
                .init(id: "allow", name: "Allow once", kind: "allow_once"),
            ])
        card.imageSession = imageSession
        card.listeningScope = listeningScope
        guard let data = try? JSONEncoder().encode(card), data.count < 16384,
            data.withUnsafeBytes({ Darwin.send(fd, $0.baseAddress, data.count, 0) }) == data.count
        else { return false }
        shutdown(fd, SHUT_WR)
        var byte: UInt8 = 0
        return recv(fd, &byte, 1, 0) == 1 && byte == 1
    }
}
