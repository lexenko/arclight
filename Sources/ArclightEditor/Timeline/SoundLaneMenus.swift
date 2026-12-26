import AppKit
import ArclightCore
import SwiftUI

struct SoundStudioClipContextMenu: View {
    let doc: EditorDocument
    let placement: SoundClipPlacement
    let time: Double
    let notes: NotePresenter?
    let dismiss: () -> Void
    @State private var submenu: Submenu = .root

    private enum Submenu { case root, role, chat }

    var body: some View {
        switch submenu {
        case .root:
            PopoverMenuSection(placement.displayName + " · " + placement.role.title)
            if placement.isRoleInferred {
                PopoverMenuSection("Role unassigned (inferred \(placement.role.title))")
            }
            if let status = placement.statusText {
                PopoverMenuSection(status)
            }
            if let part = placement.performance {
                PopoverMenuRow(title: "Edit \(part.countLabel)", symbol: "pianokeys") {
                    dismiss()
                    doc.openPerformance(placement, event: part.nearest(to: time)?.id)
                }
            } else {
                if !placement.separatedClips.isEmpty {
                    PopoverMenuRow(title: "Separate \(placement.separatedClips.count) sounds", symbol: "scissors") {
                        dismiss()
                        doc.splitRecording(placement)
                    }
                }
                if placement.canSplit(at: time) {
                    PopoverMenuRow(title: "Split here", symbol: "scissors") {
                        dismiss()
                        doc.splitRecording(placement, at: time)
                    }
                }
            }
            TimelineMomentAction(doc: doc, target: .clip(placement.key), dismiss: dismiss)
            PopoverMenuRow(title: "Chat actions", symbol: "message", hasSubmenu: true) {
                submenu = .chat
            }
            if Pref.chatEnabled, let selId = placement.key.selectionId {
                PopoverMenuRow(title: "Add note…", symbol: "bubble.left") {
                    dismiss()
                    notes?.begin(doc.chat, doc.soundNoteReferences(selId, at: time))
                }
            }
            PopoverMenuDivider()
            PopoverMenuRow(
                title: placement.isMutedByClip ? "Unmute clip" : "Mute clip",
                symbol: placement.isMutedByClip ? "speaker.wave.2" : "speaker.slash"
            ) {
                dismiss()
                doc.editSoundClip(placement.key, grow: false) { $0.mute = $0.mute == true ? nil : true }
            }
            PopoverMenuRow(
                title: "Change role", symbol: "tag", trailing: placement.role.title, hasSubmenu: true
            ) {
                submenu = .role
            }
            PopoverMenuRow(
                title: doc.soundStudio.showsAutomation ? "Hide automation curves" : "Show automation curves",
                symbol: "point.topleft.down.to.point.bottomright.curvepath"
            ) {
                dismiss()
                doc.soundStudio.showsAutomation.toggle()
            }
            if !placement.isReference, let id = placement.ref.id {
                PopoverMenuRow(title: "Duplicate at Playhead", symbol: "plus.square.on.square") {
                    dismiss()
                    doc.duplicateSound(id)
                }
            }
            PopoverMenuRow(title: "Move to Playhead", symbol: "arrow.right.to.line") {
                dismiss()
                doc.editSoundClip(placement.key, grow: true) { $0.offset = doc.time }
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Remove", symbol: "trash", destructive: true) {
                dismiss()
                if placement.isReference {
                    doc.removeAudio()
                } else if let id = placement.ref.id {
                    doc.apply([["op": "sound", "id": .string(id), "remove": true]])
                }
            }

        case .role:
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { submenu = .root }
            PopoverMenuSection("Assign stem role")
            ForEach(SoundStemRole.ordered) { role in
                PopoverMenuRow(
                    title: role.title,
                    symbol: SoundStemStyle.symbol(for: role),
                    checked: role == placement.role && !placement.isRoleInferred
                ) {
                    dismiss()
                    doc.assignSoundRole(placement.key, role: role)
                }
            }

        case .chat:
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { submenu = .root }
            SoundAIActionMenu(
                doc: doc,
                target: doc.makeSoundTimelineTarget(at: time, stem: placement.role, clip: placement.key),
                dismiss: dismiss)
        }
    }
}

struct SoundActions: View {
    let doc: EditorDocument
    let id: String
    let ref: AudioRef
    let time: Double
    let notes: NotePresenter?
    let dismiss: () -> Void
    @State private var volume = false
    var body: some View {
        PopoverMenuSection(id)
        if volume {
            PopoverMenuRow(title: "Back", symbol: "chevron.left") { volume = false }
            ForEach([2.0, 1.4, 1, 0.7, 0.5, 0.25], id: \.self) { g in
                PopoverMenuRow(title: AudioClip.dB(g), checked: (ref.gain ?? 1) == g) {
                    dismiss()
                    doc.apply([["op": "sound", "id": .string(id), "gain": g == 1 ? .null : .number(g)]])
                }
            }
        } else {
            if !doc.scene.includesSound(ref) { PopoverMenuSection("Excluded at this intensity") }
            TimelineMomentAction(doc: doc, target: .clip(.sound(id: id)), dismiss: dismiss)
            if Pref.chatEnabled {
                PopoverMenuRow(title: "Add note…", symbol: "bubble.left") {
                    dismiss()
                    notes?.begin(doc.chat, doc.soundNoteReferences(id, at: time))
                }
                PopoverMenuDivider()
            }
            PopoverMenuRow(
                title: ref.mute == true ? "Unmute" : "Mute",
                symbol: ref.mute == true ? "speaker.wave.2" : "speaker.slash"
            ) {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "mute": ref.mute == true ? .null : true]])
            }
            PopoverMenuRow(
                title: "Volume", symbol: "slider.horizontal.3", trailing: AudioClip.dB(ref.gain ?? 1), hasSubmenu: true
            ) { volume = true }
            PopoverMenuRow(title: "Duplicate at Playhead", symbol: "plus.square.on.square") {
                dismiss(); doc.duplicateSound(id)
            }
            PopoverMenuRow(title: "Move to Playhead", symbol: "arrow.right.to.line") {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "offset": .number(doc.time)]])
            }
            PopoverMenuDivider()
            PopoverMenuRow(title: "Remove", symbol: "trash", destructive: true) {
                dismiss()
                doc.apply([["op": "sound", "id": .string(id), "remove": true]])
            }
        }
    }
}
