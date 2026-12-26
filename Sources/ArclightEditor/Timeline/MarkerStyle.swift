import AppKit
import ArclightCore
import SwiftUI

enum MarkerStyle {
    private static let typeface = NSFont.systemFont(ofSize: 10.5, weight: .medium)
    static let font = Font(typeface)
    private static var fallback: Color { UI.label2 }

    static func color(_ m: Marker) -> Color { Color(arclight: m.color.map { .string($0) }) ?? fallback }

    static func textColor(_ m: Marker) -> Color {
        guard let c = NSColor(color(m)).usingColorSpace(.sRGB) else { return .black }
        let l = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return l > 0.5 ? .black : .white
    }

    struct Flag {
        let marker: Marker
        let label: String?
        let rect: CGRect
    }

    /// Use the same visible bounds for drawing, dragging and right-clicks.
    static func flags(_ markers: [Marker], map: TimeMap, width: CGFloat) -> [Flag] {
        let ordered = markers.sorted { $0.t < $1.t }
        func measure(_ name: String) -> CGFloat {
            ceil((name as NSString).size(withAttributes: [.font: typeface]).width)
        }
        return ordered.enumerated().compactMap { i, marker in
            let x = map.x(marker.t)
            let next = i + 1 < ordered.count ? map.x(ordered[i + 1].t) : width
            guard next > 0, x < width else { return nil }
            let label = fit(marker.name, room: min(width, next - 3) - x - 12, measure: measure)
            let w = label.map { measure($0) + 12 } ?? 5
            let rect = CGRect(x: x, y: 1, width: w, height: TL.markerBandH - 2)
            return rect.maxX > 0 ? Flag(marker: marker, label: label, rect: rect) : nil
        }
    }

    static func fit(_ name: String, room: CGFloat, measure: (String) -> CGFloat) -> String? {
        guard room >= 14 else { return nil }
        if measure(name) <= room { return name }
        var chars = Array(name)
        while chars.count > 1 {
            chars.removeLast()
            let s = String(chars) + "…"
            if measure(s) <= room { return s }
        }
        return nil
    }
}
