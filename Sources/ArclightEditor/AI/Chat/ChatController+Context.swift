import ArclightCore
import Foundation

extension ChatController {
    static func creativeDirection(
        editor: ChatEditorNote?, style: StyleProfile?, transcript: ChatTranscript, stages: [ChatChoice.Stage]
    ) -> String? {
        stages.contains(.look)
            ? editor?.creativeDirection(style, transcript: transcript, exploreLooks: true)
            : nil
    }

    func turnContext(answering item: String?, style: StyleProfile?) -> TurnContext {
        let editor = note()
        if let item, let state = editor?.audioState,
            let index = transcript.items.lastIndex(where: { $0.id == item && $0.kind == .user }),
            transcript.items[index].audioFeedback == nil,
            let feedback = BriefPromise.resolveNegation(
                transcript.items[index].text, against: state,
                isInitialBrief: !transcript.items[..<index].contains { $0.kind == .user })
        {
            transcript.items[index].audioFeedback = feedback
            persist()
        }
        let established = editor?.hasEstablishedLook(style) == true
        let configured = ChatSettings.directionStages
        let stages =
            firstCut
            ? [] : (transcript.firstCut == false && configured.isEmpty ? ChatChoice.Stage.direction : configured)
        let direction =
            established && transcript.firstCut == nil && !ChatSettings.hasExplicitDirection
            ? "<direction>Continue the established style. Ask once at storyboard for a new batch, unless the user requests direct work or a new look.</direction>"
            : ChatPrompt.directionNote(stages)
        return TurnContext(
            editorNote: editor?.text, projectNotes: ChatPrompt.projectNote(ProjectNotes.read(project)),
            style: ChatPrompt.styleNote(style, project: project),
            sound: ChatPrompt.soundNote(SoundNotes.read(project)), direction: direction,
            creativeDirection: Self.creativeDirection(
                editor: editor, style: style, transcript: transcript, stages: stages))
    }
}
