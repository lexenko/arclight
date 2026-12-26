import ArclightCore
import SwiftUI

struct MomentButton: View {
    let doc: EditorDocument
    @State private var hover = false

    var body: some View {
        let session = doc.moment
        let active = session.isPresented || session.needsAttention
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Button {
            withMotion(Motion.snappy) {
                if session.isPresented { doc.hideMoment() } else { doc.openMoment() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: session.proposal != nil ? "rectangle.split.2x1" : "wand.and.stars")
                Text(session.proposal != nil ? "Review changes" : "Direct a Moment")
            }
            .font(UI.small.weight(.medium)).foregroundStyle(UI.focus)
            .padding(.horizontal, 9).frame(height: 26)
            .background(UI.focus.opacity(hover || active ? 0.19 : 0.09), in: shape)
            .overlay(shape.strokeBorder(UI.focus.opacity(active ? 0.45 : 0.18)))
            .barHit()
        }
        .buttonStyle(.plain).cursor(.pointingHand).onHover { hover = $0 }
        .animation(UI.fade, value: hover)
        .accessibilityAddTraits(session.isPresented ? .isSelected : [])
        .help("Choose layers, effects and music to preview together (⇧R)")
    }
}

struct MomentPanel: View {
    let doc: EditorDocument
    @Bindable var session: MomentSession
    @FocusState private var editing: Bool
    @State private var connected = false
    @State private var provider = ""
    @State private var unsupportedProvider = false
    @State private var showProtected = false

    var body: some View {
        let review = session.proposal
        let receipt = session.receipt
        let scope = review?.scope ?? receipt?.proposal.scope ?? session.pending?.scope ?? doc.momentScope()
        let selecting = review == nil && receipt == nil && session.pending == nil
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "wand.and.stars").foregroundStyle(UI.focus)
                Text("Direct a Moment").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
                Spacer()
                IconButton(symbol: "xmark", help: "Close panel (Esc)") {
                    withMotion(Motion.snappy) { doc.hideMoment() }
                }
            }
            .padding(.horizontal, 15).frame(height: 44)
            Hairline()
            if session.choosing != nil {
                MomentPicker(doc: doc, session: session)
            } else {
                TabPage(selection: receipt != nil ? 2 : review != nil ? 1 : 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            selection(scope, editable: selecting)
                            if let receipt {
                                applied(receipt)
                            } else if let review {
                                MomentReview(doc: doc, proposal: review)
                            } else if session.pending != nil {
                                HStack(spacing: 10) {
                                    ProgressView().controlSize(.small)
                                    Text("Preparing a preview…").font(UI.font).foregroundStyle(UI.text)
                                }
                            } else if !scope.editable.isEmpty {
                                composer(scope)
                            }
                        }
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let error = session.error {
                    Text(error).font(UI.small).foregroundStyle(UI.warning).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                Hairline()
                footer(scope).padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UI.panel)
        .onAppear { refreshConnection() }
        .onReceive(NotificationCenter.default.publisher(for: .chatSettingsChanged)) { _ in refreshConnection() }
        .onChange(of: Pref.chatEnabled) { _, _ in refreshConnection() }
        .onChange(of: session.needsAttention) { _, active in if active { editing = false } }
    }

    private func refreshConnection() {
        provider = ChatSettings.backend.title
        switch BackendConnection.current(ChatSettings.backend) {
        case .cli, .acp: unsupportedProvider = Pref.chatEnabled
        default: unsupportedProvider = false
        }
        connected = (try? MomentProvider.current()) != nil
    }

    private func selection(_ scope: MomentScope, editable: Bool) -> some View {
        let audio = scope.kind.isSound
        return VStack(alignment: .leading, spacing: 12) {
            SmallCapsLabel(scope.mixed ? "Picture and sound" : audio ? "Sound" : "Picture")
            if editable {
                HStack {
                    Button {
                        editing = false; doc.beginMomentSelection()
                    } label: {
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
                    if scope.window != nil {
                        Text(scope.timeLabel).font(UI.monoSmall).foregroundStyle(UI.label2)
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
            if scope.editable.count > 1 || scope.editable.contains(where: { session.excluded.contains($0.id) }) {
                if editable && session.picked == nil {
                    let count = scope.excluding(session.excluded).editable.count
                    HStack {
                        Text("\(count) selected").foregroundStyle(UI.label2)
                        Spacer()
                        Button(count == scope.editable.count ? "Clear selection" : "Select all") {
                            session.excluded = count == scope.editable.count ? Set(scope.editable.map(\.id)) : []
                        }.buttonStyle(.plain).cursor(.pointingHand).foregroundStyle(UI.focus)
                    }
                    .font(UI.small.weight(.medium))
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(scope.editable, id: \.key) { item in
                            if editable && session.picked == nil {
                                ThemedCheckbox(
                                    audio
                                        ? TransportBar.timecode(item.firstCue ?? item.span.lowerBound) + "  "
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

    private func composer(_ scope: MomentScope) -> some View {
        let audio = scope.kind.isSound
        let enabled = !scope.excluding(session.excluded).editable.isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Hairline()
            SmallCapsLabel("Direction")
            TextField(
                "Direction", text: $session.instruction,
                prompt: Text(
                    scope.mixed
                        ? "Lift the title and soften the click…"
                        : audio ? "Lower the sound by 3 dB…" : "Slide up gently, then settle…"
                )
                .foregroundColor(UI.dim),
                axis: .vertical
            )
            .lineLimit(3...6).font(UI.font).foregroundStyle(UI.text).textFieldStyle(.plain)
            .focused($editing)
            .onChange(of: session.focusDirection, initial: true) { _, requested in
                if requested {
                    editing = true
                    session.focusDirection = false
                }
            }
            .padding(11).background(UI.field, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(editing ? UI.focus : UI.fieldBorder))
            if session.instruction.count > 2000 {
                Text("Keep the direction under 2,000 characters.").font(UI.small).foregroundStyle(UI.warning)
            }
            Text(
                scope.mixed
                    ? "Motion, scale or opacity for layers. Level, pan or fades for whole clips."
                    : audio
                        ? "Adjust level, pan or fades on whole clips. Click notes or hits in Sound to edit individual events."
                        : "Adjust motion, position, scale, rotation or opacity."
            )
            .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button {
                    ChatSettingsLink.open()
                } label: {
                    Label(
                        connected ? provider : "AI settings", systemImage: connected ? "bolt.horizontal" : "gearshape"
                    )
                    .font(UI.small.weight(.medium)).foregroundStyle(UI.label2)
                }
                .buttonStyle(.plain).cursor(.pointingHand)
                Spacer()
                if connected {
                    Text("Text only").font(UI.small).foregroundStyle(UI.dim)
                        .help(
                            "Sends the direction, playhead, selected names, times and basic properties. No media or Chat history."
                        )
                }
            }
            Hairline().padding(.vertical, 4)
            SmallCapsLabel("Try a local edit")
            HStack(spacing: 6) {
                if scope.mixed {
                    example("Scale +8%, +2 dB", "emphasize", 1)
                    example("Dim 15%, −3 dB", "soften", 1)
                } else if audio {
                    example("−3 dB", "gainDB", -3)
                    example("+2 dB", "gainDB", 2)
                    example("Fade out", "fadeOut", 0.15)
                } else {
                    example("Pulse", "pulse", 1)
                    example("Lift 24 px", "moveY", -24)
                    example("Scale +12%", "scale", 112)
                }
            }.disabled(!enabled)
        }
    }

    private func example(_ title: String, _ action: String, _ value: Double) -> some View {
        Button(title) { doc.previewMoment(action, value: value) }
            .buttonStyle(PillButtonStyle()).fixedSize().help("Preview \(title) without sending anything to AI")
    }

    private func applied(_ receipt: MomentSession.Receipt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let reversible = doc.canUndoMoment
            Label(
                reversible ? "Revision applied" : "Selection changed",
                systemImage: reversible ? "checkmark.circle.fill" : "clock.arrow.circlepath"
            )
            .font(UI.font.weight(.semibold)).foregroundStyle(reversible ? UI.success : UI.label2)
            if reversible {
                ForEach(Array(receipt.proposal.changes.enumerated()), id: \.offset) { _, row in
                    Text(row).font(UI.font).foregroundStyle(UI.text)
                }
            } else {
                Text("The reviewed layer or clip has changed. Undo is unavailable to protect later edits.")
                    .font(UI.small).foregroundStyle(UI.label2)
            }
            Button {
                doc.showMomentHistory()
            } label: {
                Label("Revision \(receipt.saved.rev) in History", systemImage: "clock.arrow.circlepath")
                    .font(UI.small.weight(.medium)).foregroundStyle(UI.focus)
            }
            .buttonStyle(.plain).cursor(.pointingHand)
        }
    }

    private func footer(_ scope: MomentScope) -> some View {
        HStack(spacing: 10) {
            if session.receipt != nil {
                Button("New direction") { doc.discardMoment() }
                Spacer()
                if doc.canUndoMoment {
                    Button {
                        doc.undoMoment()
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(PillButtonStyle(primary: true)).help("Undo only this revision")
                }
            } else if session.reviewing {
                Button("Discard") { doc.discardMoment() }
                Spacer()
                Button("Apply") { doc.applyMoment() }
                    .buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!doc.momentReady)
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                    .help("Apply as one undoable revision (⇧⌘↩)")
            } else if session.pending != nil {
                Text("No changes applied").font(UI.small).foregroundStyle(UI.dim)
                Spacer()
                Button("Cancel") { session.cancel() }
            } else if scope.editable.isEmpty {
                if scope.kind == .unmarked {
                    Text("Choose items above or mark a passage with I and O.").font(UI.small).foregroundStyle(UI.label2)
                    Spacer()
                } else if scope.kind.isSound {
                    Text("Shift-drag to mark a passage").font(UI.small).foregroundStyle(UI.label2)
                    Spacer()
                    Button("Clear marks") { doc.clearSoundRange() }.disabled(doc.soundStudio.range == nil)
                } else {
                    Text("Choose items above or select layers in Motion.").font(UI.small).foregroundStyle(UI.label2)
                    Spacer()
                }
            } else if !connected {
                Text(
                    unsupportedProvider
                        ? "For scoped AI, choose Codex or an API." : "Local edits are available offline."
                )
                .font(UI.small).foregroundStyle(UI.dim)
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(unsupportedProvider ? "AI settings" : "Connect AI") { ChatSettingsLink.open() }
                    .buttonStyle(PillButtonStyle(primary: true))
            } else {
                Text("Preview first").font(UI.small).foregroundStyle(UI.dim)
                Spacer()
                Button("Preview with AI  ⌘↩") { doc.requestMoment() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(PillButtonStyle(primary: true))
                    .disabled(
                        session.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || session.instruction.count > 2000 || scope.excluding(session.excluded).editable.isEmpty)
            }
        }
        .buttonStyle(PillButtonStyle())
        .frame(maxWidth: .infinity, minHeight: 30)
    }
}
