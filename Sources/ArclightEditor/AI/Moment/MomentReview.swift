import ArclightCore
import SwiftUI

struct MomentReview: View {
    let doc: EditorDocument
    let proposal: MomentProposal

    var body: some View {
        let audio = proposal.scope.kind.isSound
        let monitor = doc.soundStudio.comparison
        VStack(alignment: .leading, spacing: 14) {
            Hairline()
            HStack {
                SmallCapsLabel(audio ? "Audition" : "Preview")
                Spacer()
                Text("⇧⌘B").font(UI.monoSmall).foregroundStyle(UI.dim)
                    .help("Switch between Before and Proposed")
            }
            HStack(spacing: 3) {
                side(.a, title: "Before")
                side(.b, title: "Proposed")
            }
            .padding(3).background(UI.bg, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UI.border))
            HStack(spacing: 7) {
                Button {
                    doc.playMoment()
                } label: {
                    Label(doc.playing ? "Pause" : "Play", systemImage: doc.playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle())
                .help("Play or pause the selected interval (Space)")
                IconButton(symbol: "arrow.counterclockwise", help: "Play from the start of the selection") {
                    doc.playMoment(restart: true)
                }
                IconButton(symbol: "repeat", help: "Loop preview (⌘L)", active: doc.loopEnabled) { doc.toggleLoop() }
                Spacer()
                if audio && monitor.preparing {
                    ProgressView().controlSize(.small)
                    Text("Preparing…").font(UI.small).foregroundStyle(UI.dim)
                } else {
                    PlayheadText(clock: doc.clock) { TransportBar.timecode($0) }
                        .font(UI.mono).foregroundStyle(UI.label2)
                }
            }
            .disabled(!doc.momentReady)
            if proposal.animation != nil, let window = proposal.playbackWindow {
                Text(
                    "Loop  " + TransportBar.timecode(window.lowerBound) + " – "
                        + TransportBar.timecode(window.upperBound)
                )
                .font(UI.monoSmall).foregroundStyle(UI.label2)
            }
            if audio, let error = monitor.error {
                Text(error).font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
                Button("Retry audition") { doc.prepareSoundComparison() }.buttonStyle(PillButtonStyle())
            } else if audio, let match = monitor.match {
                if match.status.isMatched {
                    Toggle(
                        "Match loudness",
                        isOn: Binding(
                            get: { !monitor.originalLevels }, set: { monitor.originalLevels = !$0 })
                    )
                    .toggleStyle(.checkbox).font(UI.small).foregroundStyle(UI.label2)
                    .help("Monitor only. Leave off to judge level changes.")
                }
                Text(monitor.originalLevels ? "Original levels" : match.status.label)
                    .font(UI.small).foregroundStyle(UI.dim)
                if monitor.isWindowPreview {
                    Text("Window preview · Final mastering uses the full scene.")
                        .font(UI.small).foregroundStyle(UI.dim)
                }
            }
            Hairline()
            HStack {
                SmallCapsLabel("Changes")
                Spacer()
                Text(proposal.source).font(UI.small).foregroundStyle(UI.dim)
            }
            ForEach(Array(proposal.changes.enumerated()), id: \.offset) { _, change in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "slider.horizontal.3").font(UI.small).foregroundStyle(UI.focus)
                    Text(change).font(UI.font).foregroundStyle(UI.text).monospacedDigit()
                }
            }
            Text("Nothing is saved until you apply.").font(UI.small).foregroundStyle(UI.dim)
        }
    }

    private func side(_ side: SoundComparisonSide, title: String) -> some View {
        let active = doc.moment.side == side
        return Button {
            doc.auditionMoment(side)
        } label: {
            Text(title).font(UI.font.weight(.medium)).foregroundStyle(active ? UI.text : UI.dim)
                .frame(maxWidth: .infinity).frame(height: 30)
                .background(active ? UI.selected : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).cursor(.pointingHand).accessibilityAddTraits(active ? .isSelected : [])
        .animation(UI.fade, value: active)
    }
}
