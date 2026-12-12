import AppKit
import ArclightCore
import SwiftUI

extension JSONValue {
    var compactString: String { JSONFormat.compactString(self) ?? "" }

    static func parse(_ s: String) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: Data(s.utf8))
    }
}

extension Color {
    init?(arclight v: JSONValue?) {
        guard let c = RGBA.parse(v) else { return nil }
        self = Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    var hex: String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func h(_ x: CGFloat) -> String { String(format: "%02X", Int((x * 255).rounded())) }
        let a = ns.alphaComponent
        return "#" + h(ns.redComponent) + h(ns.greenComponent) + h(ns.blueComponent) + (a < 0.999 ? h(a) : "")
    }
}

extension NSPasteboard {
    func copyText(_ s: String) {
        clearContents()
        setString(s, forType: .string)
    }
}

func endEditing() {
    if let w = NSApp.keyWindow, w.firstResponder is NSText { w.makeFirstResponder(nil) }
}

func rounded(_ x: Double, places: Int) -> Double {
    let m = pow(10, Double(places))
    return (x * m).rounded() / m
}

extension URL {
    var tildePath: String { path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

func fmt(_ d: Double) -> String {
    if d.rounded() == d && abs(d) < 1e9 { return String(Int(d)) }
    let s = String(format: "%.3f", d).replacingOccurrences(of: "\\.?0+$", with: "", options: .regularExpression)
    return s == "-0" ? "0" : s
}

func symbol(for type: String) -> String {
    switch type {
    case "text": return "textformat"
    case "shape": return "square.on.circle"
    case "image": return "photo"
    case "group": return "folder"
    case "repeater": return "circle.grid.3x3"
    case "light": return "lightbulb"
    case "box": return "cube"
    case "model": return "cube.transparent"
    default: return "circle"
    }
}
