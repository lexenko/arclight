import ArclightCore
import Foundation
import SwiftUI

struct AIStatus: Equatable {
    enum Kind: Int { case none, connected, reading, editing }
    var kind: Kind
    var text: String
    var agent: Int32?

    static let activeWindow: TimeInterval = 30 * 60

    static func compute(agents: [AgentPresence], project: URL, now: Date = Date()) -> AIStatus {
        let path = Presence.key(project)
        let here = agents.filter { $0.project == path }
        if let a = here.first(where: { $0.activity(now: now) == .editing }) {
            return AIStatus(kind: .editing, text: "\(a.displayName) is editing…", agent: a.pid)
        }
        if let a = here.first(where: { $0.activity(now: now) == .reading }) {
            return AIStatus(kind: .reading, text: "\(a.displayName) is reading…", agent: a.pid)
        }
        let active = agents.filter { a in
            guard let d = a.lastCallDate, now.timeIntervalSince(d) < activeWindow else { return false }
            return a.project == path || a.projects.contains(path)
        }
        switch active.count {
        case 0: return AIStatus(kind: .none, text: "No AI connected", agent: nil)
        case 1: return AIStatus(kind: .connected, text: "\(active[0].displayName) connected", agent: active[0].pid)
        default: return AIStatus(kind: .connected, text: "\(active.count) AI agents connected", agent: nil)
        }
    }

    static func compute(for doc: EditorDocument, agents: [AgentPresence], now: Date) -> AIStatus {
        compute(agents: agents, project: doc.url, now: now)
    }

    var isBusy: Bool { kind == .reading || kind == .editing }

    var dotColor: Color {
        switch kind {
        case .none: return UI.faint
        case .connected: return UI.success
        case .reading, .editing: return UI.ai
        }
    }

    var help: String {
        switch kind {
        case .none: return "No AI agent is connected through MCP. Click to see how to connect one. (⌥⌘A)"
        case .connected: return "\(text). Click for the AI panel: activity, notes, disconnect. (⌥⌘A)"
        case .reading, .editing: return "\(text) Click to watch its activity. (⌥⌘A)"
        }
    }
}

struct SecondsWhile: TimelineSchedule {
    let on: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = start
        return AnyIterator {
            defer { next = on ? next?.addingTimeInterval(1) : nil }
            return next
        }
    }
}
