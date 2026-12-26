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
    /// Interactive emphasis, distinct from a filled primary button and from stem colors.
    static var focus: Color {
        switch AppTheme.current {
        case .dark: Color(hex: 0xADC2FF)
        case .light: Color(hex: 0x3556BB)
        default: accent
        }
    }
    static var ai: Color { focus }
    static var isDark: Bool { p.isDark }
    static var scheme: ColorScheme { p.isDark ? .dark : .light }

    static func stemTint(_ role: SoundStemRole) -> Color {
        switch (role, isDark) {
        case (.music, true): return Color(hex: 0x818CF8)
        case (.music, false): return Color(hex: 0x4F46E5)
        case (.ambience, true): return Color(hex: 0x2DD4BF)
        case (.ambience, false): return Color(hex: 0x0D9488)
        case (.sfx, true): return Color(hex: 0xFBBF24)
        case (.sfx, false): return Color(hex: 0xD97706)
        case (.voice, true): return Color(hex: 0xFB7185)
        case (.voice, false): return Color(hex: 0xE11D48)
        }
    }

    static let font = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let label = Font.system(size: 10.5, weight: .semibold)
    static let mono = Font.system(size: 12, design: .monospaced)
    static let monoSmall = Font.system(size: 11, design: .monospaced)

    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.9)
    static let fade = Animation.easeOut(duration: 0.16)
}

struct Palette {
    var isDark: Bool
    var bg, panel, raised, field, border, fieldBorder, hover, selected: Color
    var text, label2, dim, faint, accent, onAccent: Color
    var danger = Color(hex: 0xEF4444), warning = Color(hex: 0xEAB308), success = Color(hex: 0x22C55E)
}
extension Color {
    init(hex: UInt32) {
        self = Color(
            .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
