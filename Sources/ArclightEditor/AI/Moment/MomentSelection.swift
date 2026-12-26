import ArclightCore
import SwiftUI

struct MomentSelection: View {
    let doc: EditorDocument
    let session: MomentSession
    let scope: MomentScope
    let editable: Bool
    let selectedCount: Int
    @Binding var showProtected: Bool
    let choose: () -> Void

    var body: some View {
        let audio = scope.kind.isSound
        return VStack(alignment: .leading, spacing: 12) {
            SmallCapsLabel(scope.mixed ? "Picture and sound" : audio ? "Sound" : "Picture")
            if editable {
                HStack {
                    Button(action: choose) {
                        Label("Choose layers & sounds", systemImage: "checklist")
                    }.buttonStyle(PillButtonStyle(primary: scope.editable.isEmpty, compact: true))
                    Spacer(minLength: 0)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: scope.mixed ? "play.rectangle" : audio ? "waveform" : "square.on.square")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(audio ? UI.stemTint(.sfx) : UI.focus)
                    .frame(width: 36, height: 36)
                    .background(UI.raised, in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(scope.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(UI.text)
                        .lineLimit(1).truncationMode(.middle).help(scope.title)
                    let timeLabel = scope.timeLabel
                    if !timeLabel.isEmpty {
                        Text(timeLabel).font(UI.monoSmall).foregroundStyle(UI.label2)
                    }
                }
            }
            if let hint = scope.hint, scope.kind != .unmarked {
                Text(hint).font(UI.font).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            }
            if editable {
                if session.picked != nil {
                    Button("Follow timeline selection") { session.followTimeline() }
                        .buttonStyle(PillButtonStyle(compact: true))
                } else if audio && doc.soundStudio.active && doc.soundStudio.range != nil {
                    Button("Clear passage") {
                        doc.clearSoundRange()
                        session.excluded.removeAll()
                    }.buttonStyle(PillButtonStyle(compact: true))
                }
                if scope.hint == nil || scope.kind == .unmarked {
                    Text(
                        scope.editable.isEmpty
                            ? "Pick items across the scene, or Shift-drag the ruler for complete Foley clips."
                            : "Describe a change or try a local edit. Compare Before and Proposed, then apply or discard."
                    )
                    .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
                }
            }
            targets
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "lock.fill").font(.system(size: 10))
                Text(
                    scope.mixed
                        ? "Only selected layers and clips can change"
                        : audio ? "Picture and all other audio locked" : "All other layers and audio locked"
                )
                .font(UI.small.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(UI.label2)
            protectedItems
        }
    }

    @ViewBuilder private var targets: some View {
        let audio = scope.kind.isSound
        let canChoose = editable && session.picked == nil
        if scope.editable.count > 1 || selectedCount != scope.editable.count {
            if canChoose {
                HStack {
                    Text("\(selectedCount) selected").foregroundStyle(UI.label2)
                    Spacer()
                    Button(selectedCount == scope.editable.count ? "Clear selection" : "Select all") {
                        session.excluded = selectedCount == scope.editable.count ? Set(scope.editable.map(\.id)) : []
                    }.buttonStyle(.plain).cursor(.pointingHand).foregroundStyle(UI.focus)
                }
                .font(UI.small.weight(.medium))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(scope.editable, id: \.key) { item in
                        if canChoose {
                            ThemedCheckbox(
                                audio
                                    ? TransportBar.timecode(item.cue) + "  "
                                        + item.name : item.name,
                                isOn: Binding(
                                    get: { !session.excluded.contains(item.id) },
                                    set: { included in
                                        if included {
                                            session.excluded.remove(item.id)
                                        } else {
                                            session.excluded.insert(item.id)
                                        }
                                    })
                            )
                            .font(UI.font).foregroundStyle(UI.text)
                            .lineLimit(1).help(item.name)
                        } else {
                            HStack(spacing: 6) {
                                Label(item.name, systemImage: item.symbol).font(UI.small)
                                    .foregroundStyle(UI.text).lineLimit(1).help(item.name)
                                Spacer(minLength: 0)
                                Button(TransportBar.timecode(item.cue)) { doc.locateMomentTarget(item) }
                                    .buttonStyle(.plain).cursor(.pointingHand).font(UI.monoSmall).foregroundStyle(
                                        UI.focus
                                    )
                                    .help("Go just before this cue")
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: CGFloat(min(scope.editable.count, 4)) * 24)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder private var protectedItems: some View {
        if !scope.protected.isEmpty {
            if scope.editable.isEmpty {
                Text("\(scope.protected.count) protected").font(UI.small.weight(.medium)).foregroundStyle(UI.dim)
            } else {
                Button {
                    withMotion(Motion.snappy) { showProtected.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showProtected ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text("\(scope.protected.count) protected").font(UI.small)
                    }.foregroundStyle(UI.dim)
                }
                .buttonStyle(.plain).cursor(.pointingHand)
            }
            if showProtected || scope.editable.isEmpty {
                ForEach(Array(scope.protected.enumerated()), id: \.offset) { _, item in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(UI.small.weight(.medium)).foregroundStyle(UI.text).lineLimit(1)
                            Text(item.reason).font(UI.small).foregroundStyle(UI.dim)
                        }
                        Spacer()
                        if editable, let range = item.wholeClip, let id = item.clipID {
                            Button(item.includesTail ? "Include tail" : "Whole clip") {
                                doc.useWholeClip(range, id: id)
                            }
                            .buttonStyle(PillButtonStyle(compact: true))
                            .help(
                                item.includesTail
                                    ? "Include \(item.name) through the end of the scene"
                                    : "Select only \(item.name) across its full duration")
                        }
                    }
                }
            }
        }
    }
}
