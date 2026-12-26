import ArclightCore
import SwiftUI

struct SoundOutputMeter: View {
    let meter: SoundStudioMeter
    let preparingMix: Bool

    private func norm(_ db: Double) -> CGFloat {
        CGFloat(max(0, min(1, (db + 60.0) / 60.0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Output").font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                Text("dBFS").font(UI.label).foregroundStyle(UI.dim)
                Spacer()
                Text(preparingMix ? "Preparing audio" : meter.status.label)
                    .font(UI.small)
                    .foregroundStyle((meter.status == .muted || meter.clipped) && UI.isDark ? UI.warning : UI.dim)
                if meter.clipped {
                    Button {
                        meter.clearClip()
                    } label: {
                        Text("CLIP").font(UI.label).foregroundStyle(UI.text)
                            .padding(.horizontal, 5).frame(height: 22)
                            .background(UI.danger.opacity(0.27), in: RoundedRectangle(cornerRadius: 4))
                    }.buttonStyle(.plain).cursor(.pointingHand)
                        .accessibilityLabel("Clear peak warning")
                        .help("Peak reached 0 dBFS · click to reset")
                }
            }.lineLimit(1).frame(height: 22)
            channelBar(label: "L", level: meter.leftDB, peak: meter.peakHoldLeftDB)
            channelBar(label: "R", level: meter.rightDB, peak: meter.peakHoldRightDB)
            GeometryReader { proxy in
                ForEach([-60, -48, -36, -24, -12, 0], id: \.self) { tick in
                    Text(tick == 0 ? "0" : "−\(-tick)").font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(UI.dim)
                        .position(x: norm(Double(tick)) * proxy.size.width, y: 6)
                }
            }.frame(height: 12).padding(.leading, 16).padding(.trailing, 32)
                .accessibilityHidden(true)
        }.padding(.horizontal, UI.inset).padding(.top, 4).padding(.bottom, 8)
    }

    private func channelBar(label: String, level: Double, peak: Double) -> some View {
        HStack(spacing: 6) {
            Text(label).font(UI.monoSmall.weight(.medium)).foregroundStyle(UI.label2)
                .frame(width: 10, alignment: .leading)
            GeometryReader { g in
                let w = max(1, g.size.width)
                let fillW = w * norm(level)
                let holdX = w * norm(peak)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(UI.fieldBorder)
                    // Keep the warning and overload colors fixed at the loud end of the scale.
                    LinearGradient(
                        stops: [
                            .init(color: UI.success, location: 0.75), .init(color: UI.warning, location: 0.90),
                            .init(color: UI.danger, location: 0.99),
                        ], startPoint: .leading, endPoint: .trailing
                    )
                    .mask(alignment: .leading) { Rectangle().frame(width: fillW) }
                    ForEach(1...4, id: \.self) { tick in
                        Rectangle().fill(UI.panel.opacity(0.8)).frame(width: 1)
                            .offset(x: w * CGFloat(tick) / 5)
                    }
                    if peak > -58 {
                        Rectangle()
                            .fill(peak >= -0.5 ? UI.danger : UI.text)
                            .frame(width: 2)
                            .offset(x: max(0, min(w - 2, holdX - 1)))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 2))
            }
            .frame(height: 8)
            Text(level <= -59 ? "−∞" : String(format: "%.0f", level))
                .font(UI.monoSmall).foregroundStyle(UI.label2)
                .monospacedDigit().frame(width: 26, alignment: .trailing)
        }.frame(height: 11)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label == "L" ? "Left channel" : "Right channel")
            .accessibilityValue(level <= -59 ? "Silent" : "\(Int(level.rounded())) decibels")
    }
}
