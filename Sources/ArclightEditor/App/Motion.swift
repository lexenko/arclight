import AppKit
import SwiftUI

enum Motion {
    static let popoverOpen: TimeInterval = 0.16
    static let popoverClose: TimeInterval = 0.10
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func animation(_ a: Animation) -> Animation? { reduce ? nil : a }

    static var snappy: Animation { reduce ? UI.fade : UI.snappy }

    // One curve for a selection and its page, including changes made from a shortcut.
    static var tabs: Animation? {
        animation(.timingCurve(0.22, 0.72, 0.25, 1, duration: 0.24))
    }

    static var tabPage: AnyTransition {
        guard !reduce else { return .identity }
        return .asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity)
    }

    static var row: AnyTransition {
        reduce ? .opacity : .opacity.combined(with: .offset(y: -6))
    }
}
