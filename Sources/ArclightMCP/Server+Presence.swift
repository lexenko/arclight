import ArclightCore
import Foundation

extension MCPServer {
    func startPresence() {
        publishesPresence = true
        presence.project = store.map { Presence.key($0.url) }
        presence.projects = store.map { [Presence.key($0.url)] } ?? []
        publishPresence()
        let pid = presence.pid
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            src.setEventHandler {
                Presence.remove(pid: pid); exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    func publishPresence() {
        guard publishesPresence else { return }
        Presence.write(presence)
    }
}
