import ArclightCore
import SwiftUI

struct ChatReviewSettings: View {
    let backend: ChatBackendKind
    @Binding var detail: AISettingsDetail?
    @State private var stages = Set(ChatSettings.hasExplicitDirection ? ChatSettings.directionStages : [])
    @State private var directorEye = ChatSettings.directorEye
    @State private var independentReview = ChatSettings.independentReview

    var body: some View {
        AISettingsDisclosure(
            title: "New chats", summary: stages.isEmpty ? "Make it for me" : "Step by step",
            section: .direction, detail: $detail
        ) { directionSection }
        if backend == .codex {
            AISettingsDisclosure(
                title: "Automatic reviews", summary: reviewSummary, section: .reviews, detail: $detail
            ) { reviewSection }
        }
    }

    private var reviewSummary: String {
        switch (directorEye, independentReview) {
        case (false, false): return "Off"
        case (true, false): return "Director’s Eye"
        case (false, true): return "Independent art review"
        case (true, true): return "Both on"
        }
    }

    @ViewBuilder
    private var reviewSection: some View {
        Label("Reviews and revisions use additional time and account quota.", systemImage: "clock")
            .font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
        reviewOption(
            "Director’s Eye",
            isOn: Binding(
                get: { directorEye },
                set: {
                    directorEye = $0; ChatSettings.directorEye = $0
                }
            ),
            note:
                "In Make it for me, Codex checks frames and audio measurements against your request. It can revise a new cut up to twice."
        )
        reviewOption(
            "Independent art review",
            isOn: Binding(
                get: { independentReview },
                set: {
                    independentReview = $0; ChatSettings.independentReview = $0
                }
            ),
            note:
                "A separate Codex session uses your OpenAI login without custom CLI settings. It reads frames before seeing the brief, then checks them against it. Only passing drafts reach the choice card. Corrections stop after three tries or repeated rejections."
        )
    }

    private func reviewOption(_ label: String, isOn: Binding<Bool>, note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ThemedSwitch(isOn: isOn).accessibilityLabel(label)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(UI.font.weight(.medium)).foregroundStyle(UI.text)
                Text(note).font(UI.small).foregroundStyle(UI.label2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var directionSection: some View {
        Text("Choose where Arclight pauses for your input.")
            .font(UI.small).foregroundStyle(UI.label2)
        ForEach(ChatChoice.Stage.direction, id: \.self) { st in
            ThemedCheckbox(question(st), isOn: binding(st))
        }
        Text(
            "Leave all off for Make it for me. Selecting any stage starts new chats in Step by step. You can change modes in Chat options."
        )
        .font(UI.small).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func question(_ stage: ChatChoice.Stage) -> String {
        switch stage {
        case .world: "Pitch 2–3 distinct audiovisual worlds before building"
        case .brief: "Confirm the goal and audience"
        case .look: "Show stills or short motion studies so I can pick a style"
        case .storyboard: "Show the scenes in order before animating"
        case .motion: "Let me choose how fast and smoothly things move"
        case .sound: "Let me choose the sound"
        }
    }

    private func binding(_ st: ChatChoice.Stage) -> Binding<Bool> {
        Binding(
            get: { stages.contains(st) },
            set: { on in
                if on { stages.insert(st) } else { stages.remove(st) }
                ChatSettings.directionStages = Array(stages)
            })
    }
}
