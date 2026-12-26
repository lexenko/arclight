import AppKit
import ArclightCore
import SwiftUI

struct ActivityPanel: View {
    let doc: EditorDocument
    @Preference(Pref.activityWho) private var who = ActivityFeed.Who.all.rawValue
    @Preference(Pref.activityThisScene) private var thisScene = false
    @Preference(Pref.activityReads) private var showReads = true
    @State private var expanded: String?

    var body: some View {
        let filter = ActivityFeed.Filter(
            who: ActivityFeed.Who(rawValue: who) ?? .all, scene: thisScene ? doc.scene.id : nil, reads: showReads)
        let days = ActivityFeed.days(ActivityFeed.group(ActivityFeed.filter(doc.activity, filter)))
        VStack(spacing: 0) {
            filters
            Hairline()
            TabPage(selection: "\(who)|\(thisScene)|\(showReads)") {
                list(days)
                    .animation(doc.playing ? nil : Motion.animation(UI.fade), value: days.isEmpty)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func list(_ days: [ActivityFeed.Day]) -> some View {
        if days.isEmpty {
            empty(filtered: !doc.activity.isEmpty).transition(.opacity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.items) { it in
                                ActivityRow(doc: doc, item: it, expanded: expanded == it.id) {
                                    withMotion(Motion.snappy) { expanded = expanded == it.id ? nil : it.id }
                                }
                                .transition(Motion.row)
                            }
                        } header: {
                            SmallCapsLabel(day.label, color: UI.faint)
                                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                .background(UI.panel)
                                .overlay(alignment: .bottom) { Hairline() }
                        }
                    }
                }
                .animation(doc.playing ? nil : Motion.animation(UI.snappy), value: days.first?.items.first?.id)
            }
            .transition(.opacity)
        }
    }

    private var filters: some View {
        HStack(spacing: 0) {
            SmallCapsLabel("Activity").padding(.leading, 4).padding(.trailing, 6)
                .lineLimit(1).fixedSize()
            ForEach(ActivityFeed.Who.allCases, id: \.self) { w in
                let on = who == w.rawValue
                Button {
                    who = w.rawValue
                } label: {
                    Text(w.title).font(.system(size: 11, weight: .medium))
                        .tabPill(
                            selected: on, padding: 7, height: 20, gap: 1, hitHeight: 32)
                }
                .buttonStyle(.plain).cursor(.pointingHand).help(w.help).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 2)
            IconButton(
                symbol: "scope",
                help: thisScene ? "Showing this scene only — click to show all scenes" : "Show this scene only",
                active: thisScene
            ) { thisScene.toggle() }
            IconButton(
                symbol: showReads ? "eye" : "eye.slash",
                help: showReads ? "Hide read-only calls (scene_get, previews…)" : "Show read-only calls",
                active: !showReads
            ) { showReads.toggle() }
        }
        .tabIndicator(for: who, radius: 5)
        .padding(.horizontal, 8).padding(.vertical, 5)
    }

    private func empty(filtered: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: filtered ? "line.3.horizontal.decrease" : "sparkles").font(.system(size: 20))
                .foregroundStyle(UI.faint)
            Text(filtered ? "Nothing matches" : "No activity yet").font(UI.font).foregroundStyle(UI.label2)
            Text(
                filtered
                    ? "Try All, all scenes, or showing reads."
                    : "Every change an AI agent makes to this project shows up here as it happens, with one-click revert."
            )
            .font(UI.small).foregroundStyle(UI.dim).multilineTextAlignment(.center).fixedSize(
                horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ActivityFeed.Who {
    var title: String {
        switch self {
        case .all: return "All"
        case .ai: return "AI"
        case .you: return "You"
        }
    }

    var help: String {
        switch self {
        case .all: return "Everything"
        case .ai: return "Only AI agent calls"
        case .you: return "Only your edits"
        }
    }
}
