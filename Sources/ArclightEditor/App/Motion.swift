import AppKit
import SwiftUI

enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func animation(_ a: Animation) -> Animation? { reduce ? nil : a }

    static var snappy: Animation { reduce ? UI.fade : UI.snappy }

    static func page(forward: Bool) -> AnyTransition {
        guard !reduce else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    static var row: AnyTransition {
        reduce ? .opacity : .opacity.combined(with: .offset(y: -6))
    }
}
