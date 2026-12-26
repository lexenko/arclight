import SwiftUI

/// The browser and expanded lanes offer the same direct edit for a part.
/// Imported mixes never claim to contain editable events.
enum SoundPartAction: Equatable {
    case performance(String)
    case split(Int)

    init?(_ placement: SoundClipPlacement) {
        if let part = placement.performance {
            self = .performance(part.countLabel)
        } else {
            let count = placement.separatedClips.count
            guard count > 1 else { return nil }
            self = .split(count)
        }
    }
}

struct SoundPartButton: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    let action: SoundPartAction
    @State private var hover = false

    private var title: String {
        switch action {
        case .performance(let count): return count
        case .split(let count): return "Split \(count)"
        }
    }

    private var description: String {
        switch action {
        case .performance: return "Edit \(title) in \(placement.displayName)"
        case .split(let count): return "Split \(placement.displayName) into \(count) clips at silent gaps"
        }
    }

    var body: some View {
        let tint = placement.isAudiblySuppressed ? UI.dim : UI.stemTint(placement.role)
        Button {
            switch action {
            case .performance: doc.openPerformance(placement)
            case .split: doc.splitRecording(placement)
            }
        } label: {
            HStack(spacing: 3) {
                if case .split = action { Image(systemName: "scissors") }
                Text(title).monospacedDigit()
            }
            .font(.system(size: 11, weight: .medium)).lineLimit(1)
            .foregroundStyle(hover ? UI.text : tint)
            .padding(.horizontal, 6).frame(minWidth: 54, minHeight: 23)
            .background(tint.opacity(hover ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .accessibilityLabel(description).help(description)
    }
}
