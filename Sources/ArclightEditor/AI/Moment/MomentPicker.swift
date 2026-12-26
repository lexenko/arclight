import ArclightCore
import SwiftUI

extension EditorDocument {
    /// Visible copy helps identify anonymous text layers. It stays local to this
    /// picker and never becomes a label in a provider request.
    func momentTextHints() -> [String: String] {
        var hints = [String: String]()
        for node in scene.nodes where node.type == "text" {
            guard let text = node.props["text"]?.rawValue(at: time)?.string else { continue }
            let line = text.prefix(256).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !line.isEmpty, line != node.name { hints[node.id] = line }
        }
        return hints
    }

    func beginMomentSelection() {
        guard moment.isPresented, !moment.needsAttention else { return }
        moment.choosing = Set(momentScope().excluding(moment.excluded).editable.map(\.key))
        moment.error = nil
        moment.receipt = nil
        moment.focusDirection = false
    }

    func confirmMomentSelection() {
        guard let keys = moment.choosing, !keys.isEmpty, keys.count <= 64, !moment.needsAttention else { return }
        moment.picked = keys
        moment.choosing = nil
        moment.excluded.removeAll()
        moment.error = nil
        moment.focusDirection = true
    }

    func locateMomentTarget(_ target: MomentScope.Target) {
        let range = moment.reviewWindow ?? 0...scene.duration
        let cue = max(range.lowerBound, min(range.upperBound, target.cue - 0.24))
        playing = false
        time = clampedTime(cue)
        followPlayhead()
        redrawViewer()
    }
}

/// Selecting from this list never changes timeline marks, mute, solo or the layer
/// selection. The user may combine disjoint cues and freely switch between tabs.
struct MomentPicker: View {
    let doc: EditorDocument
    let session: MomentSession
    enum Source: String, CaseIterable {
        case layer = "Picture", effect = "Foley", music = "Score"
        var role: SoundStemRole? {
            switch self {
            case .layer: nil
            case .effect: .sfx
            case .music: .music
            }
        }
    }

    @State private var source: Source = .layer
    @State private var query = ""

    var body: some View {
        let keys = session.choosing ?? []
        let scope = doc.availableMomentTargets(role: source.role)
        let hints = source == .layer ? doc.momentTextHints() : [:]
        let targets = scope.editable.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || $0.id.localizedCaseInsensitiveContains(query)
                || hints[$0.id]?.localizedCaseInsensitiveContains(query) == true
        }
        .sorted { ($0.cue, $0.name, $0.id) < ($1.cue, $1.name, $1.id) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose layers and sounds").font(UI.font.weight(.semibold)).foregroundStyle(UI.text)
            Text("Pick across tabs and times. Only checked items can change. Sound edits apply to whole clips.")
                .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            AnimatedTabs(options: Source.allCases, selection: $source, fill: true) { tab in
                let n = keys.filter { $0.role == tab.role }.count
                return n > 0 ? "\(tab.rawValue) \(n)" : tab.rawValue
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(UI.dim)
                TextField(source == .layer ? "Find by name or text" : "Find by name", text: $query).textFieldStyle(
                    .plain
                ).foregroundStyle(UI.text)
                if !query.isEmpty {
                    IconButton(symbol: "xmark.circle.fill", help: "Clear search") { query = "" }
                }
            }.font(UI.small).padding(8).background(UI.field, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Text("\(keys.count) selected").foregroundStyle(UI.label2)
                Spacer()
                Button("Clear all") { session.choosing = [] }.buttonStyle(.plain).cursor(.pointingHand)
                    .disabled(keys.isEmpty).foregroundStyle(UI.focus)
            }.font(UI.small)
            Hairline()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if targets.isEmpty {
                        Text(query.isEmpty ? "No eligible items in \(source.rawValue)." : "No matches.")
                            .font(UI.font).foregroundStyle(UI.label2)
                    }
                    ForEach(targets, id: \.key) { item in
                        HStack(spacing: 8) {
                            ThemedCheckbox(
                                isOn: Binding(
                                    get: { session.choosing?.contains(item.key) == true },
                                    set: { enabled in
                                        if enabled {
                                            session.choosing?.insert(item.key)
                                        } else {
                                            session.choosing?.remove(item.key)
                                        }
                                    })
                            ) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).font(UI.font).foregroundStyle(UI.text).lineLimit(1)
                                        .truncationMode(.middle).help(item.name)
                                    if let copy = hints[item.id] {
                                        Text(verbatim: copy).font(UI.small).foregroundStyle(UI.label2).lineLimit(1)
                                            .help(copy)
                                    }
                                }
                            }
                            .disabled(keys.count >= 64 && !keys.contains(item.key))
                            Spacer(minLength: 0)
                            Button {
                                doc.locateMomentTarget(item)
                            } label: {
                                Text(TransportBar.timecode(item.cue)).font(UI.monoSmall).foregroundStyle(UI.focus)
                            }.buttonStyle(.plain).cursor(.pointingHand).help("Go just before \(item.name)")
                        }.frame(minHeight: 24)
                    }
                    if !scope.protected.isEmpty && query.isEmpty {
                        Hairline()
                        Text("\(scope.protected.count) protected").font(UI.small.weight(.medium)).foregroundStyle(
                            UI.dim)
                        ForEach(Array(scope.protected.enumerated()), id: \.offset) { _, item in
                            HStack {
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(item.reason)
                            }.font(UI.small).foregroundStyle(UI.dim)
                        }
                    }
                }.padding(.trailing, 4)
            }.frame(maxHeight: .infinity)
            Hairline()
            HStack {
                Button("Cancel") { session.choosing = nil }.buttonStyle(PillButtonStyle())
                Spacer()
                Button("Use selection") { doc.confirmMomentSelection() }
                    .buttonStyle(PillButtonStyle(primary: true)).disabled(keys.isEmpty || keys.count > 64)
            }
        }
        .padding(16)
        .onChange(of: source) { _, _ in query = "" }
        .onAppear {
            if keys.contains(where: { $0.role == .sfx }) {
                source = .effect
            } else if keys.contains(where: { $0.role == .music }) {
                source = .music
            } else if doc.soundStudio.active && keys.isEmpty {
                if !doc.availableMomentTargets(role: .sfx).editable.isEmpty {
                    source = .effect
                } else if !doc.availableMomentTargets(role: .music).editable.isEmpty {
                    source = .music
                }
            }
        }
    }
}
