import AppKit
import SwiftUI
import Testing

@testable import ArclightEditor

@Suite(.serialized) struct ChatImageViewerTests {
    @Test @MainActor func eachFrameGetsAnIndependentFullScreenCapableWindow() throws {
        _ = NSApplication.shared
        let frame = NSImage(size: NSSize(width: 480, height: 270))
        let first = ChatImageWindowController(image: frame, title: "look-h rev 2 at t=0.5")
        let second = ChatImageWindowController(image: frame, title: "look-i rev 1 at t=0.5")
        defer { first.close(); second.close() }
        let window = try #require(first.window)
        #expect(window !== second.window)
        #expect(window.title == "look-h rev 2 at t=0.5")
        #expect(window.styleMask.contains([.resizable, .closable]))
        #expect(window.collectionBehavior.contains(.fullScreenPrimary))
        #expect(window.tabbingMode == .disallowed)
        #expect(window.sheetParent == nil)
    }

    @Test func pinchAnchorsToThePointerAndReturningToFitRecenters() {
        let size = CGSize(width: 800, height: 450)
        let zoomed = ChatImageTransform().adjusted(size, in: size, by: 2, at: UnitPoint(x: 0.75, y: 0.5))
        #expect(zoomed.pan == CGSize(width: -200, height: 0))
        let fit = zoomed.adjusted(size, in: size, by: 0.1)
        #expect(fit.zoom == 1)
        #expect(fit.pan == .zero)
    }

    @Test func dragAndResizeKeepTheImageInBounds() {
        let frame = CGSize(width: 480, height: 270)
        let size = CGSize(width: 800, height: 800)
        let dragged = ChatImageTransform().adjusted(frame, in: size, by: 2, drag: CGSize(width: -900, height: 900))
        #expect(dragged.pan == CGSize(width: -400, height: 50))
        let resized = dragged.adjusted(frame, in: CGSize(width: 400, height: 800))
        #expect(resized.pan == CGSize(width: -200, height: 0))
        #expect(resized.adjusted(frame, in: size, by: 100).zoom == ChatImageTransform.maxZoom)
    }
}
