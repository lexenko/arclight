import SwiftUI

extension View {
    func hitArea() -> some View { contentShape(Rectangle()) }
    func barHit() -> some View { modifier(BarHit()) }
}

private struct BarHitHeightKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
extension EnvironmentValues {
    var barHitHeight: CGFloat? {
        get { self[BarHitHeightKey.self] }
        set { self[BarHitHeightKey.self] = newValue }
    }
}

private struct BarHit: ViewModifier {
    @Environment(\.barHitHeight) private var height
    func body(content: Content) -> some View { content.frame(height: height).contentShape(Rectangle()) }
}
