import ArclightCore
import SwiftUI

typealias Scene = ArclightCore.Scene

enum UI {
    static var p: Palette { AppTheme.current.palette }
    static var bg: Color { p.bg }
    static var panel: Color { p.panel }
    static var raised: Color { p.raised }
    static var field: Color { p.field }
    static var border: Color { p.border }
    static var fieldBorder: Color { p.fieldBorder }
    static var hover: Color { p.hover }
    static var selected: Color { p.selected }
    static var text: Color { p.text }
    static var label2: Color { p.label2 }
    static var dim: Color { p.dim }
    static var faint: Color { p.faint }
    static var accent: Color { p.accent }
    static var onAccent: Color { p.onAccent }
    static var danger: Color { p.danger }
    static var warning: Color { p.warning }
    static var success: Color { p.success }
    static var ai: Color { p.ai }
    static var isDark: Bool { p.isDark }
    static var scheme: ColorScheme { p.isDark ? .dark : .light }

    static let font = Font.system(size: 12.5)
    static let small = Font.system(size: 11.5)
    static let label = Font.system(size: 10.5, weight: .semibold)
    static let mono = Font.system(size: 12, design: .monospaced)
    static let monoSmall = Font.system(size: 10.5, design: .monospaced)

    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.9)
    static let fade = Animation.easeOut(duration: 0.16)
}

struct Palette {
    var isDark: Bool
    var bg, panel, raised, field, border, fieldBorder, hover, selected: Color
    var text, label2, dim, faint, accent, onAccent: Color
    var danger = Color(hex: 0xEF4444), warning = Color(hex: 0xEAB308), success = Color(hex: 0x22C55E),
        ai = Color(hex: 0xA78BFA)
}
extension Color {
    init(hex: UInt32) {
        self = Color(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
