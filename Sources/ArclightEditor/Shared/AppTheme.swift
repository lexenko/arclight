import AppKit
import ArclightCore
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case dark, light, vitesseDark, vitesseLight, gruvboxDark, gruvboxLight, nord, tokyoNight, catppuccin
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .vitesseDark: return "Vitesse Dark"
        case .vitesseLight: return "Vitesse Light"
        case .gruvboxDark: return "Gruvbox Dark"
        case .gruvboxLight: return "Gruvbox Light"
        case .nord: return "Nord"
        case .tokyoNight: return "Tokyo Night"
        case .catppuccin: return "Catppuccin Mocha"
        }
    }

    // Every UI color read participates in SwiftUI observation, even in nested hosting views.
    @Observable fileprivate final class ThemeState {
        var current: AppTheme
        init(_ theme: AppTheme) { current = theme }
    }
    private static let state = ThemeState(stored)
    private static let palettes = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makePalette()) })
    private static var applied: AppTheme?

    static var current: AppTheme { state.current }

    static var stored: AppTheme { AppTheme(rawValue: Pref.store.string(forKey: Pref.theme) ?? "") ?? .dark }

    var appearance: NSAppearance? { NSAppearance(named: palette.isDark ? .darkAqua : .aqua) }

    static func apply(_ t: AppTheme) {
        let d = Pref.store
        if d.string(forKey: Pref.theme) != t.rawValue { d.set(t.rawValue, forKey: Pref.theme) }
        if current != t { state.current = t }
        guard applied != t else { return }
        applied = t
        NSApp?.appearance = t.appearance
        for w in NSApp?.windows ?? [] { style(w) }
        NotificationCenter.default.post(name: .appThemeChanged, object: nil)
    }

    static func syncFromDefaults() {
        let t = stored
        if t != applied || t != current { apply(t) }
    }

    static func style(_ w: NSWindow) {
        let t = current
        w.appearance = t.appearance
        if let c = w.contentView as? ThemedWindowContent {
            w.backgroundColor = NSColor(c.windowBackground.color(t.palette))
        }
    }

    static func resetForTesting() { state.current = stored; applied = nil }

    var palette: Palette { Self.palettes[self] ?? makePalette() }

    private func makePalette() -> Palette {
        func P(_ dark: Bool, _ c: [UInt32]) -> Palette {
            let k = c.map { Color(hex: $0) }
            return Palette(
                isDark: dark, bg: k[0], panel: k[1], raised: k[2], field: k[3], border: k[4], fieldBorder: k[5],
                hover: k[6], selected: k[7], text: k[8], label2: k[9], dim: k[10], faint: k[11], accent: k[12],
                onAccent: k[13])
        }
        switch self {
        case .dark:
            return P(
                true,
                [
                    0x0D0E11, 0x18191D, 0x27292F, 0x202126, 0x303239, 0x383A43, 0x2D3038, 0x393D48, 0xF4F5F8, 0xC7CAD2,
                    0xA5A9B5, 0x8D929F, 0xF5F6FA, 0x121318,
                ])
        case .light:
            return P(
                false,
                [
                    0xEDEEF2, 0xF8F9FB, 0xFFFFFF, 0xFFFFFF, 0xDEE0E6, 0xCFD2DA, 0xEBEDF2, 0xDEE2ED, 0x181A20, 0x393E49,
                    0x595F6D, 0x686F7E, 0x191B21, 0xFFFFFF,
                ])
        case .vitesseDark:
            return P(
                true,
                [
                    0x121212, 0x181818, 0x222222, 0x1B1B1B, 0x2A2A2A, 0x363636, 0x252525, 0x2F3A33, 0xDBD7CA, 0xBFBAAA,
                    0x959DA5, 0x5E6066, 0x4D9375, 0x121212,
                ])
        case .vitesseLight:
            return P(
                false,
                [
                    0xF4F4F2, 0xFFFFFF, 0xFFFFFF, 0xF7F7F7, 0xE7E7E7, 0xD8D8D8, 0xF0F0EE, 0xE2EDE6, 0x393A34, 0x4E4F47,
                    0x6F7069, 0xA0ADA0, 0x1C6B48, 0xFFFFFF,
                ])
        case .gruvboxDark:
            return P(
                true,
                [
                    0x1D2021, 0x282828, 0x32302F, 0x1D2021, 0x3C3836, 0x504945, 0x3C3836, 0x504945, 0xEBDBB2, 0xD5C4A1,
                    0xA89984, 0x7C6F64, 0xFABD2F, 0x282828,
                ])
        case .gruvboxLight:
            return P(
                false,
                [
                    0xF2E5BC, 0xFBF1C7, 0xF9F5D7, 0xF9F5D7, 0xE5D5AD, 0xD5C4A1, 0xEBDBB2, 0xE0CFA5, 0x3C3836, 0x504945,
                    0x7C6F64, 0xA89984, 0xAF3A03, 0xFBF1C7,
                ])
        case .nord:
            return P(
                true,
                [
                    0x242933, 0x2E3440, 0x3B4252, 0x272C36, 0x3B4252, 0x4C566A, 0x3B4252, 0x434C5E, 0xECEFF4, 0xD8DEE9,
                    0xA3ABBA, 0x6B7689, 0x88C0D0, 0x2E3440,
                ])
        case .tokyoNight:
            return P(
                true,
                [
                    0x16161E, 0x1A1B26, 0x24283B, 0x16161E, 0x292E42, 0x3B4261, 0x292E42, 0x33395A, 0xC0CAF5, 0xA9B1D6,
                    0x828BB8, 0x565F89, 0x7AA2F7, 0x16161E,
                ])
        case .catppuccin:
            return P(
                true,
                [
                    0x11111B, 0x181825, 0x1E1E2E, 0x11111B, 0x313244, 0x45475A, 0x313244, 0x45475A, 0xCDD6F4, 0xBAC2DE,
                    0xA6ADC8, 0x6C7086, 0xCBA6F7, 0x11111B,
                ])
        }
    }
}

/// Every AppHostingView installs the same theme, including new windows
/// whose callers haven't selected a button or field style explicitly.
struct ThemedRoot<Content: View>: View {
    let content: Content
    var body: some View {
        content
            .buttonStyle(PillButtonStyle(compact: true))
            .textFieldStyle(.plain)
            .preferredColorScheme(UI.scheme).tint(UI.accent).defaultAppStorage(Pref.store)
    }
}

extension View {
    func themedRoot() -> ThemedRoot<Self> { ThemedRoot(content: self) }
}
