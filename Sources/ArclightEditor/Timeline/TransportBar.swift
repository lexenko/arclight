import AppKit
import ArclightCore
import SwiftUI

struct TransportBar: View {
    let doc: EditorDocument
    var isSoundStudio = false

    @AppStorage("timeline.detailedControls") private var detailed = false
    @State private var showAIActions = false

    enum Density { case full, compact, tight }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if detailed { bar(.full) }
            bar(.compact)
            bar(.tight)
        }
        .padding(.horizontal, 8).frame(height: 36)
        .environment(\.barHitHeight, 36)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipped()
        .onAppear {
            AudioPlayback.attach(doc)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openSoundStudioAIActions)) { n in
            if isSoundStudio, (n.object as? EditorDocument) === doc {
                showAIActions = true
            }
        }
    }

    private func bar(_ d: Density) -> some View {
        HStack(spacing: 4) {
            if !doc.scene.isDraft {
                Button {
                    doc.showProject()
                } label: {
                    if d == .tight {
                        Image(systemName: "film.stack")
                    } else {
                        Label("Project", systemImage: "film.stack").fixedSize()
                    }
                }.buttonStyle(PillButtonStyle(compact: true)).help("Play the whole project with its joined sound mix")
            }
            IconButton(symbol: "backward.end.fill", help: "Start (Home)") {
                doc.playing = false; doc.time = 0
            }
            if d == .full { IconButton(symbol: "chevron.left", help: "Previous frame (←)") { doc.step(-1) } }
            IconButton(
                symbol: doc.playing ? "pause.fill" : "play.fill", help: "Play / stop (Space)", active: doc.playing
            ) { doc.togglePlay() }
            if d == .full { IconButton(symbol: "chevron.right", help: "Next frame (→)") { doc.step(1) } }
            IconButton(symbol: "repeat", help: loopHelp, active: doc.loopEnabled) { doc.toggleLoop() }
            PlayheadText(clock: doc.clock) { Self.timecode($0) }
                .font(UI.mono).foregroundStyle(UI.text).frame(width: 78, alignment: .leading)
                .padding(.leading, 6).fixedSize()
                .help("Playhead · ← → step frames, Home / End jump")
            ViewThatFits(in: .horizontal) {
                if detailed { info(duration: true, frame: true, chips: true) }
                info(duration: true, frame: false, chips: true)
                info(duration: false, frame: false, chips: true)
                info(duration: false, frame: false, chips: false)
            }
            Spacer(minLength: 4)
            if isSoundStudio {
                DirectWithAIButton(doc: doc, isPresented: $showAIActions, compact: d == .tight).fixedSize()
            }
            if d != .tight || doc.monitorVolume != 1 || doc.soloSound != nil || doc.soundStudio.soloStem != nil {
                MonitorButton(doc: doc)
            }
            Button {
                doc.snapping.toggle()
            } label: {
                Text("Snap").font(UI.small).foregroundStyle(doc.snapping ? UI.text : UI.faint).fixedSize()
                    .padding(.horizontal, 7).frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(doc.snapping ? UI.hover : .clear))
                    .barHit()
            }
            .buttonStyle(.plain).help("Snap to playhead, keyframes, layer edges and markers (N)").cursor(.pointingHand)
            Hairline(vertical: true).frame(height: 16).padding(.horizontal, d == .tight ? 1 : 4)
            if d != .tight {
                IconButton(symbol: "minus.magnifyingglass", help: "Zoom out (⌘−, ⌥ + scroll)") {
                    doc.zoomTimeline(by: 1 / 1.5)
                }
            }
            Button {
                doc.zoomToFit()
            } label: {
                Text(
                    abs(doc.tlZoom - 1) < 0.02 ? "Fit" : String(format: doc.tlZoom < 1 ? "%.1f×" : "%.0f×", doc.tlZoom)
                )
                .font(UI.monoSmall).foregroundStyle(UI.dim).frame(width: 34, height: 22).barHit()
            }
            .buttonStyle(.plain).help(
                "Timeline zoom — click to fit the whole scene (⇧Z). ⌥-scroll or pinch to zoom, scroll sideways to pan; it keeps going past END."
            ).cursor(.pointingHand)
            if d != .tight {
                IconButton(symbol: "plus.magnifyingglass", help: "Zoom in (⌘=, ⌥ + scroll, pinch)") {
                    doc.zoomTimeline(by: 1.5)
                }
            }
            Hairline(vertical: true).frame(height: 16).padding(.horizontal, d == .tight ? 1 : 4)
            if isSoundStudio {
                Button {
                    NotificationCenter.default.post(name: .openStudioLibrary, object: doc)
                } label: {
                    if d == .tight { Image(systemName: "plus") } else { Label("Sound", systemImage: "plus") }
                }
                .buttonStyle(PillButtonStyle(compact: true))
                .fixedSize().help("Browse included sounds or import an audio file")
                .accessibilityLabel("Add sound")
            } else {
                AddLayerMenu(doc: doc)
            }
            TimelineOptions(doc: doc, detailed: $detailed, showSteps: d != .full)
        }
    }

    @ViewBuilder private func info(duration: Bool, frame: Bool, chips: Bool) -> some View {
        HStack(spacing: 6) {
            if duration {
                Text("/ " + timecode(doc.scene.duration)).font(UI.mono).foregroundStyle(UI.faint).fixedSize()
            }
            if frame {
                let fps = doc.fps
                PlayheadText(clock: doc.clock) { "f\(Int(($0 * fps).rounded()))" }
                    .font(UI.monoSmall).foregroundStyle(UI.faint).fixedSize()
            }
            if doc.isPastEnd {
                Text(chips ? "PAST END" : "END+").font(.system(size: 8.5, weight: .bold)).tracking(0.5).foregroundStyle(
                    UI.warning
                )
                .padding(.horizontal, 5).frame(height: 16).fixedSize()
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.warning.opacity(0.6), lineWidth: 1))
                .help(
                    "The playhead is after the scene's end: the viewer shows the last frame. Drag END on the ruler to make the scene longer."
                )
            }
            if doc.playing && doc.rate != 1 {
                Text(String(format: "%@%g×", doc.rate < 0 ? "◀︎ " : "", abs(doc.rate))).font(UI.monoSmall)
                    .foregroundStyle(UI.text).fixedSize()
            }
            if chips, let w = doc.workArea { WorkAreaChip(range: w) { doc.workArea = nil }.fixedSize() }
        }
    }

    private var loopHelp: String {
        let state = doc.loopEnabled ? "on" : "off — playback stops at the end"
        return "Loop \(state) (⌘L). ⌥-drag on the ruler to loop a work area."
    }

    private func timecode(_ t: Double) -> String { Self.timecode(t) }

    static func timecode(_ t: Double) -> String {
        let centiseconds = Int((t * 100).rounded())
        let s = centiseconds / 100, cs = centiseconds % 100
        return String(format: "%02d:%02d.%02d", s / 60, s % 60, cs)
    }
}

private struct WorkAreaChip: View {
    let range: ClosedRange<Double>
    let clear: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "repeat").font(.system(size: 8, weight: .semibold)).foregroundStyle(UI.dim)
            Text("\(fmt((range.lowerBound * 100).rounded() / 100))–\(fmt((range.upperBound * 100).rounded() / 100))s")
                .font(UI.monoSmall).foregroundStyle(UI.label2)
            Button(action: clear) {
                Image(systemName: "xmark").font(.system(size: 7, weight: .bold)).foregroundStyle(
                    hover ? UI.text : UI.dim
                )
                .frame(width: 14, height: 16).hitArea()
            }
            .buttonStyle(.plain).onHover { hover = $0 }.cursor(.pointingHand).help("Clear the work area")
        }
        .padding(.horizontal, 6).frame(height: 18)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(UI.border, lineWidth: 1))
        .help("Work area — playback loops inside it. ⌥-drag on the ruler to change, ⌥-click to clear.")
    }
}

private struct PlayheadText: View {
    let clock: PlayClock
    let text: (Double) -> String
    var body: some View { Text(text(clock.time)).monospacedDigit() }
}

private struct TimelineOptions: View {
    let doc: EditorDocument
    @Binding var detailed: Bool
    let showSteps: Bool
    @State private var open = false

    var body: some View {
        IconButton(symbol: "ellipsis", help: "Timeline options", active: open) { open.toggle() }
            .fastPopover(isPresented: $open, edge: .top, align: .trailing) {
                VStack(spacing: 2) {
                    PopoverMenuRow(
                        title: "Show frame controls", detail: "Frame number and step buttons when space allows",
                        symbol: "film", checked: detailed
                    ) {
                        open = false
                        detailed.toggle()
                    }
                    if showSteps {
                        PopoverMenuDivider()
                        PopoverMenuRow(title: "Previous frame", symbol: "chevron.left", trailing: "←") {
                            open = false; doc.step(-1)
                        }
                        PopoverMenuRow(title: "Next frame", symbol: "chevron.right", trailing: "→") {
                            open = false; doc.step(1)
                        }
                    }
                }.padding(6).frame(width: 250)
            }
    }
}

struct SoundRangeChip: View {
    let doc: EditorDocument
    let range: SoundTimelineRange
    @State private var editing = false
    @State private var hoverClear = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                editing.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "selection.pin.in.out").font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(UI.ai)
                    Text(
                        "\(TransportBar.timecode(range.startSeconds))–\(TransportBar.timecode(range.endSeconds))"
                    )
                    .font(UI.monoSmall).foregroundStyle(UI.text)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).cursor(.pointingHand)
            .help("AI range (f\(range.startFrame)–f\(range.endFrameExclusive)) · click to edit or loop")
            .fastPopover(isPresented: $editing, edge: .top, align: .trailing) {
                SoundRangeEditor(doc: doc, range: range) { editing = false }
            }

            Button {
                doc.clearSoundRange()
            } label: {
                Image(systemName: "xmark").font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(hoverClear ? UI.text : UI.dim)
                    .frame(width: 14, height: 16).hitArea()
            }
            .buttonStyle(.plain).onHover { hoverClear = $0 }.cursor(.pointingHand)
            .help("Clear AI range (⌥X)")
        }
        .padding(.horizontal, 6).frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(UI.ai.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(UI.ai.opacity(0.45), lineWidth: 1))
    }
}

struct SoundRangeEditor: View {
    let doc: EditorDocument
    let range: SoundTimelineRange
    let dismiss: () -> Void
    @State private var startText = ""
    @State private var endText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SmallCapsLabel("AI Sound Range")
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Start (s)").font(UI.small).foregroundStyle(UI.dim)
                    FieldBox { TextField("0.00", text: $startText) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("End (s)").font(UI.small).foregroundStyle(UI.dim)
                    FieldBox { TextField("2.00", text: $endText) }
                }
            }
            Text("Frames f\(range.startFrame)–f\(range.endFrameExclusive) · \(fmt(range.fps)) fps")
                .font(UI.monoSmall).foregroundStyle(UI.faint)
            HStack {
                Button("Loop this range") {
                    doc.loopSoundRange()
                    dismiss()
                }
                Spacer()
                Button("Apply") {
                    if let s = Double(startText), let e = Double(endText), e > s {
                        doc.setSoundRange(from: s, to: e)
                    }
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(primary: true, compact: true))
            }.buttonStyle(PillButtonStyle(compact: true))
        }
        .popoverChrome(width: 240)
        .onAppear {
            startText = String(format: "%.3f", range.startSeconds)
            endText = String(format: "%.3f", range.endSeconds)
        }
    }
}

struct DirectWithAIButton: View {
    let doc: EditorDocument
    @Binding var isPresented: Bool
    var compact = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            if compact {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
            } else {
                Label("Direct with AI", systemImage: "sparkles").font(.system(size: 11.5, weight: .medium))
            }
        }
        .buttonStyle(PillButtonStyle(primary: true, compact: true))
        .help("Direct audio with AI at the selected range or playhead (⇧R)")
        .fastPopover(isPresented: $isPresented, edge: .top, align: .trailing) {
            TimelinePanel {
                SoundAIActionMenu(doc: doc, target: doc.makeSoundTimelineTarget()) {
                    isPresented = false
                }
            }
        }
    }
}
