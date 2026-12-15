import ArclightCore
import Foundation
import Observation

@Observable final class ActivityMonitor {
    private(set) var entries: [ActivityEntry] = []
    @ObservationIgnored private var stampSeen: Date?
    @ObservationIgnored private var offset: UInt64 = 0

    func refresh(project url: URL, force: Bool = false) {
        let f = ActivityLog.url(url)
        let stamp = (try? FileManager.default.attributesOfItem(atPath: f.path)[.modificationDate]) as? Date
        guard force || stamp != stampSeen else { return }
        stampSeen = stamp
        if !force, offset > 0, let more = ActivityLog.read(project: url, after: offset) {
            offset = more.offset
            guard !more.entries.isEmpty else { return }
            let known = Set(entries.suffix(64).map(\.id))
            let fresh = more.entries.filter { !known.contains($0.id) }
            guard !fresh.isEmpty else { return }
            entries = Array((entries + fresh).suffix(400))
            return
        }
        let size = ActivityLog.size(project: url)
        entries = ActivityLog.read(project: url, limit: 400)
        offset = size
    }

}
