import ArclightCore
import SwiftUI

private struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = 0

    func body(content: Content) -> some View {
        if Motion.reduce {
            content
        } else {
            content
                .overlay {
                    GeometryReader { g in
                        LinearGradient(
                            colors: [.clear, UI.text.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing
                        )
                        .frame(width: 56)
                        .offset(x: phase * (g.size.width + 56) - 56)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { phase = 1 }
                }
        }
    }
}

extension View {
    func shimmering(_ on: Bool = true) -> some View { modifier(ShimmerIf(on: on)) }
}

private struct ShimmerIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.modifier(Shimmer()) } else { content }
    }
}
