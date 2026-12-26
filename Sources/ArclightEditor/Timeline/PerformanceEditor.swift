import AppKit
import ArclightCore
import SwiftUI

struct PerformanceHeader: View {
    let doc: EditorDocument
    let focus: PhraseFocus
    var body: some View {
        HStack(spacing: 6) {
            Button {
                doc.closePerformance()
            } label: {
                Label("Tracks", systemImage: "chevron.left")
            }.buttonStyle(PillButtonStyle(compact: true)).help("Back to all tracks (Esc)")
            Text(focus.key.selectionId ?? doc.soundRef(focus.key)?.src ?? "")
                .font(UI.small.weight(.semibold)).foregroundStyle(UI.text)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            if doc.soundStudio.printing != nil {
                ProgressView().controlSize(.small).help("Rendering the new sound…")
            } else if let id = focus.key.selectionId {
                IconButton(symbol: "headphones", help: "Solo this part", active: doc.soloSound == id) {
                    doc.toggleClipSolo(id)
                }
            }
        }.padding(.horizontal, 9)
    }
}

struct PerformanceEditor: View {
    let doc: EditorDocument
    let part: PhraseTimeline
    let focus: PhraseFocus
    let width: CGFloat
    @State private var press: PerformanceGrid.Hit?
    @State private var draft: PhraseTimeline.Event?
    @State private var hover: PerformanceGrid.Handle?
    @State private var scrubbing = false
    @State private var inserting = false
    @State private var dragging = false

    private static let scale: CGFloat = 40
    private var tint: Color {
        guard let ref = doc.soundRef(focus.key) else { return UI.focus }
        return UI.stemTint(SoundStemRole.resolve(ref.role, isReference: focus.key == .reference))
    }

    var body: some View {
        let map = TimeMap(doc: doc, width: width)
        let selected = part.visible.first { $0.id == focus.index } ?? part.nearest(to: doc.time)
        GeometryReader { geo in
            let footer: CGFloat = geo.size.height >= 155 ? 32 : 0
            let height = max(36, geo.size.height - footer)
            let rect = CGRect(x: 0, y: 5, width: width, height: height - 10)
            let grid = PerformanceGrid(part, rect: rect, map: map, compact: false)
            HStack(spacing: 0) {
                if let event = draft ?? selected {
                    PerformanceControls(doc: doc, part: part, event: event)
                        .frame(width: TL.nameW - Self.scale)
                        .disabled(doc.soundStudio.printing != nil)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        scaleLabels(grid, height: height)
                        Hairline(vertical: true)
                        roll(grid, height: height, selected: selected?.id)
                    }.frame(height: height)
                    if footer > 0 {
                        HStack(spacing: 0) {
                            Text("ALL").font(.system(size: 9, weight: .semibold)).foregroundStyle(UI.dim)
                                .frame(width: Self.scale + 1)
                            navigator(map)
                        }.frame(height: footer)
                    }
                }
            }
        }.background(UI.panel)
            .onChange(of: focus.key) { clearGesture() }
            .onChange(of: part.phrase) { clearGesture() }
    }

    private func scaleLabels(_ grid: PerformanceGrid, height: CGFloat) -> some View {
        Canvas { ctx, _ in
            for pitch in grid.low...grid.high {
                let stride = grid.step < 6 ? 4 : grid.step < 11 ? 2 : 1
                guard pitch % stride == 0 else { continue }
                let text = part.instrument.pitched ? part.name(for: Double(pitch)) : String(format: "%+d", pitch)
                let label = Text(text).font(.system(size: 10, design: .monospaced)).foregroundColor(UI.label2)
                ctx.draw(label, at: CGPoint(x: Self.scale - 6, y: grid.y(Double(pitch))), anchor: .trailing)
            }
        }.frame(width: Self.scale, height: height).background(UI.raised.opacity(0.4))
    }

    private func roll(_ grid: PerformanceGrid, height: CGFloat, selected: Int?) -> some View {
        Canvas { ctx, size in
            let full = CGRect(origin: .zero, size: size)
            ctx.fill(Path(full), with: .color(UI.bg))
            for pitch in grid.low...grid.high {
                let y = grid.y(Double(pitch)) - grid.step / 2
                let black = part.instrument.pitched && [1, 3, 6, 8, 10].contains((pitch % 12 + 12) % 12)
                let row = CGRect(x: 0, y: y, width: width, height: grid.step - 0.5)
                ctx.fill(Path(row), with: .color(black ? UI.panel.opacity(0.75) : UI.raised.opacity(0.7)))
            }
            var division = part.phrase.bpm.map { 60 / $0 / part.rate } ?? 1
            while division * grid.map.pps < 32 { division *= 2 }
            while division * grid.map.pps > 112 { division /= 2 }
            let first = floor((grid.map.offset - part.origin) / division)
            let count = Int(width / (grid.map.pps * division)) + 3
            for i in 0..<count {
                let t = part.origin + (first + Double(i)) * division
                ctx.fill(
                    Path(TimelineInk.lineRect(grid.map.x(t), width: 1, height: height)),
                    with: .color(UI.border.opacity(0.85)))
            }
            let left = grid.map.x(part.bounds.lowerBound)
            if left > 0 {
                ctx.fill(Path(CGRect(x: 0, y: 0, width: left, height: height)), with: .color(UI.bg.opacity(0.66)))
            }
            TimelineInk.drawPastEnd(ctx, size, endX: grid.map.x(part.bounds.upperBound))
            grid.draw(ctx, tint: tint, selected: selected, preview: draft)
        }
        .frame(width: width, height: height)
        .overlay(TimelineInk.Playhead(clock: doc.clock, map: grid.map))
        .clipped().contentShape(Rectangle())
        .onContinuousHover {
            if case .active(let point) = $0 { hover = grid.hit(point, selected: selected)?.handle } else { hover = nil }
        }
        .cursor(
            press?.handle == .move ? .closedHand : hover == .move ? .openHand : hover == nil ? .arrow : .resizeLeftRight
        )
        .help(
            "Drag to move or tune. Trim the edges. Option-click an empty spot to add, or hold Option while dragging for fine timing."
        )
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { g in
                guard doc.soundStudio.printing == nil else { return }
                if press == nil && !scrubbing && !inserting {
                    endEditing()
                    if let hit = grid.hit(g.startLocation, selected: selected) {
                        doc.playing = false
                        doc.soundStudio.performance?.index = hit.event.id
                        press = hit
                    } else if NSEvent.modifierFlags.contains(.option) && selected != nil {
                        inserting = true
                    } else {
                        scrubbing = true
                    }
                }
                if scrubbing {
                    doc.scrub(to: grid.map.t(g.location.x), tolerance: grid.map.snapTolerance)
                } else if let press, abs(g.translation.width) + abs(g.translation.height) > 2 {
                    dragging = true
                    draft = grid.drag(
                        press, by: g.translation, fps: doc.fps,
                        snap: doc.snapping && !NSEvent.modifierFlags.contains(.option))
                }
            }.onEnded { g in
                if inserting, let selected, abs(g.translation.width) + abs(g.translation.height) < 4 {
                    var t = grid.map.t(g.location.x)
                    if doc.snapping { t = (t * doc.fps).rounded() / doc.fps }
                    if part.contains(t) {
                        doc.editFocusedEvent(.insert(like: selected, time: t, pitch: grid.pitch(at: g.location.y)))
                    } else {
                        doc.flash("Add the event inside this part’s time range.")
                    }
                } else if scrubbing {
                    doc.publishTime()
                } else if dragging, let draft {
                    doc.editFocusedEvent(.update(draft))
                } else if let press {
                    doc.selectEvent(press.event)
                }
                clearGesture()
            }
        )
        .timelineContext(at: { grid.hit($0, selected: selected)?.event }) { event, dismiss in
            PopoverMenuSection("\(part.name(for: event.pitch)) · \(TransportBar.timecode(event.time))")
            PopoverMenuRow(title: "Duplicate", symbol: "plus.square.on.square") {
                dismiss()
                doc.editFocusedEvent(.duplicate(event.id))
            }
            PopoverMenuRow(
                title: part.events.count == 1 ? "Delete last event and clip" : "Delete event",
                symbol: "trash", destructive: true
            ) {
                dismiss()
                doc.editFocusedEvent(.delete(event.id))
            }
        }
    }

    private func clearGesture() {
        press = nil
        draft = nil
        dragging = false
        scrubbing = false
        inserting = false
    }

    private func navigator(_ map: TimeMap) -> some View {
        let span = doc.scene.duration
        return Canvas { ctx, size in
            let unit = size.width / max(0.01, span)
            let frame = CGRect(x: map.offset * unit, y: 3, width: doc.tlVisible * unit, height: size.height - 6)
            let shape = Path(roundedRect: frame, cornerRadius: 3)
            ctx.fill(shape, with: .color(tint.opacity(0.17)))
            for event in part.visible {
                let h = 6 + 12 * SoundPhrase.effort(forPeakDB: event.db)
                let mark = CGRect(x: event.time * unit, y: size.height / 2 - h / 2, width: 2, height: h)
                ctx.fill(Path(mark), with: .color(tint.opacity(0.87)))
            }
            ctx.stroke(shape, with: .color(tint.opacity(0.8)), lineWidth: 1)
        }
        .frame(width: width).contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { g in
                let center = g.location.x * span / max(1, width)
                doc.setTimelineOffset(min(max(0, span - doc.tlVisible), center - doc.tlVisible / 2))
            }
        )
        .help("Drag to browse the whole performance")
        .accessibilityLabel("Browse the whole performance")
    }
}

private struct PerformanceControls: View {
    let doc: EditorDocument
    let part: PhraseTimeline
    let event: PhraseTimeline.Event

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 6) {
                HStack(spacing: 2) {
                    IconButton(symbol: "chevron.left", help: "Previous event (←)") { doc.stepEvent(-1) }
                    let visible = part.visible
                    Text("\((visible.firstIndex { $0.id == event.id } ?? 0) + 1) of \(visible.count)")
                        .font(UI.small.weight(.medium)).monospacedDigit().foregroundStyle(UI.text)
                        .frame(maxWidth: .infinity)
                    IconButton(symbol: "chevron.right", help: "Next event (→)") { doc.stepEvent(1) }
                    IconButton(symbol: doc.playing ? "stop.fill" : "play.fill", help: "Play from this event") {
                        if doc.playing {
                            doc.playing = false
                        } else {
                            doc.time = max(0, event.time - 0.12)
                            doc.togglePlay()
                        }
                    }
                }
                field("Start", value: event.time, unit: "s") { $0.time = $1 }
                field("Length", value: event.gate, unit: "s", allowAuto: true) { $0.gate = $1 == 0 ? nil : $1 }
                    .help("How long the note is held, in seconds. Use 0 for the instrument’s natural duration.")
                field(
                    part.instrument.pitched ? "Pitch" : "Tune", value: event.pitch,
                    unit: part.instrument.pitched ? part.name(for: event.pitch) : "st"
                ) { $0.pitch = $1 }
                .help(
                    part.instrument.pitched
                        ? "MIDI note number. Use ↑ and ↓ for semitones or Option for fine tuning."
                        : "Semitones relative to the original recording.")
                field("Level", value: event.db, unit: "dB") { $0.db = $1 }
                HStack(spacing: 5) {
                    Button("Duplicate") { doc.editFocusedEvent(.duplicate(event.id)) }
                        .help("Copy this event (⌘D)")
                    Button(part.events.count == 1 ? "Delete clip" : "Delete") {
                        doc.editFocusedEvent(.delete(event.id))
                    }.help(part.events.count == 1 ? "Delete the last event and its clip (⌫)" : "Delete this event (⌫)")
                }.buttonStyle(PillButtonStyle(compact: true))
                if doc.soundStudio.printing != nil {
                    Text("Rendering sound…").font(UI.small).foregroundStyle(UI.focus)
                } else if let warning = part.levelWarning(at: event) {
                    Text(warning).font(.system(size: 11, weight: .medium)).foregroundStyle(UI.warning)
                        .help("Gain automation and mute still apply to edited notes. Check the Clip inspector.")
                } else {
                    Text("⌥-click to add · Drag to move").font(.system(size: 10)).foregroundStyle(UI.dim)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .id(event.id)
        }.frame(maxHeight: .infinity)
    }

    private func field(
        _ title: String, value: Double?, unit: String, allowAuto: Bool = false,
        set: @escaping (inout PhraseTimeline.Event, Double) -> Void
    ) -> some View {
        HStack(spacing: 4) {
            Text(title).font(UI.small).foregroundStyle(UI.label2).frame(width: 43, alignment: .leading)
            TextCommitField(
                text: value.map { fmt(rounded($0, places: 4)) } ?? "", mono: true,
                placeholder: "Auto"
            ) { text in
                let value = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
                guard let number = Double(allowAuto && value.isEmpty ? "0" : value), number.isFinite
                else { doc.flash("Enter a number for \(title.lowercased())"); return }
                var edited = event
                set(&edited, number)
                doc.editFocusedEvent(.update(edited))
            }.accessibilityLabel(title)
            Text(unit).font(UI.monoSmall).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(UI.label2)
                .frame(width: 45, alignment: .leading)
        }
    }
}
