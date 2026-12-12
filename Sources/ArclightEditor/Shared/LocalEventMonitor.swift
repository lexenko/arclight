import AppKit

final class LocalEventMonitor {
    private let mask: NSEvent.EventTypeMask
    private let handler: (NSEvent) -> NSEvent?
    private var token: Any?

    init(_ mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) {
        self.mask = mask
        self.handler = handler
    }

    var isInstalled: Bool { token != nil }

    func install() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler)
    }

    func remove() {
        guard let t = token else { return }
        NSEvent.removeMonitor(t)
        token = nil
    }

    deinit { remove() }
}
