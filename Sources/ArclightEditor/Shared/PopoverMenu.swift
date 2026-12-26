import AppKit
import SwiftUI

struct PopoverMenuSection: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        SmallCapsLabel(title)
            .padding(.horizontal, 8).padding(.top, 5).padding(.bottom, 2)
    }
}

struct PopoverMenuDivider: View {
    var body: some View { Hairline().padding(.vertical, 3) }
}

struct PopoverMenuRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var image: NSImage? = nil
    var trailing: String? = nil
    var checked: Bool = false
    var destructive: Bool = false
    var disabled: Bool = false
    var hasSubmenu: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 14, height: 14)
                        .foregroundStyle(UI.label2)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(destructive ? UI.danger : checked ? UI.accent : hover ? UI.text : UI.label2)
                        .frame(width: 14)
                } else if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(UI.accent)
                        .frame(width: 12)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(UI.small.weight(checked ? .semibold : .regular))
                        .foregroundStyle(disabled ? UI.faint : destructive ? UI.danger : UI.text)
                        .lineLimit(1)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(UI.dim)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(hasSubmenu ? UI.small : .system(size: 10, design: .monospaced))
                        .foregroundStyle(hasSubmenu ? UI.dim : UI.faint)
                        .lineLimit(1)
                }
                if hasSubmenu {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(UI.faint)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, detail == nil ? 5 : 6)
            .frame(minHeight: detail == nil ? 25 : nil)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover && !disabled ? UI.hover : .clear))
            .hitArea()
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .cursor(disabled ? .arrow : .pointingHand)
        .onHover { hover = $0 }
    }
}

struct PopoverMenuToggle: View {
    let title: String
    @Binding var isOn: Bool
    var trailing: String? = nil
    @State private var hover = false

    var body: some View {
        Button {
            withMotion(Motion.snappy) { isOn.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark" : "")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(UI.accent)
                    .frame(width: 12)
                Text(title).font(UI.small).foregroundStyle(UI.text).lineLimit(1)
                Spacer(minLength: 6)
                if let trailing, !trailing.isEmpty {
                    Text(trailing).font(.system(size: 10, design: .monospaced)).foregroundStyle(UI.faint)
                }
            }
            .padding(.horizontal, 8).frame(height: 25)
            .background(RoundedRectangle(cornerRadius: 5).fill(hover ? UI.hover : .clear))
            .hitArea()
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
    }
}
