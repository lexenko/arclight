import SwiftUI

extension UI {
    static let inset: CGFloat = 14
    static let labelWidth: CGFloat = 84
    static let rowHeight: CGFloat = 26
    static let headerHeight: CGFloat = 30
    static let rowSpacing: CGFloat = 6
    static let nestIndent: CGFloat = 10
}

private struct InspectorIndentKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    var inspectorIndent: CGFloat {
        get { self[InspectorIndentKey.self] }
        set { self[InspectorIndentKey.self] = newValue }
    }
}
