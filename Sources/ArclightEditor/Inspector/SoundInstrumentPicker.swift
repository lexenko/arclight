import ArclightCore
import SwiftUI

struct SoundInstrumentPicker: View {
    let doc: EditorDocument
    let key: SoundClipKey
    let part: PhraseTimeline
    private var phrase: SoundPhrase { part.phrase }
    private var name: String { phrase.voice.map(StudioLibraryCatalog.voiceName) ?? phrase.sample ?? "Sound" }

    private func choose(_ voice: String) {
        guard let p = doc.soundStemLayout().placement(for: key), p.ref.phrase == phrase else {
            doc.flash("This part changed. Select it again.")
            return
        }
        doc.editEvent(.voice(voice), in: p)
    }

    @State private var open = false
    @State private var group: SoundPhrase.VoiceFamily?

    private func voiceOrder(_ a: String, _ b: String) -> Bool {
        StudioLibraryCatalog.voiceName(a).localizedStandardCompare(StudioLibraryCatalog.voiceName(b))
            == .orderedAscending
    }

    var body: some View {
        FieldButton(
            spacing: 5, height: 24,
            action: {
                group = nil
                open.toggle()
            }
        ) {
            Text(name).font(UI.small).foregroundStyle(UI.text).lineLimit(1).truncationMode(.middle)
        }
        .fastPopover(isPresented: $open, align: .trailing) {
            VStack(alignment: .leading, spacing: 1) {
                if let group {
                    PopoverMenuRow(title: group.title, symbol: "chevron.left") { self.group = nil }
                    PopoverMenuDivider()
                    // Keep Back above the scroll view, including for the full Foley catalog.
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(group.names.sorted(by: voiceOrder), id: \.self) { voice in
                                    let supported = phrase.supportsVoice(voice)
                                    PopoverMenuRow(
                                        title: StudioLibraryCatalog.voiceName(voice), checked: phrase.voice == voice,
                                        disabled: !supported
                                    ) {
                                        open = false
                                        if voice != phrase.voice { choose(voice) }
                                    }
                                    .help(supported ? voice : "\(voice) is outside this part’s pitch range")
                                    .id(voice)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(13, CGFloat(group.names.count)) * 26)
                        .onAppear {
                            if let voice = phrase.voice, group.names.contains(voice) {
                                reader.scrollTo(voice, anchor: .center)
                            }
                        }
                    }
                } else {
                    ForEach(phrase.voiceFamilies, id: \.title) { family in
                        PopoverMenuRow(
                            title: family.title, checked: phrase.voice.map(family.names.contains) == true,
                            hasSubmenu: true
                        ) { group = family }
                    }
                }
            }.padding(6).frame(width: 238)
        }
        .frame(maxWidth: 130, alignment: .trailing)
        .disabled(doc.soundStudio.printing != nil)
        .accessibilityLabel("Change instrument, \(name)")
        .help("Change the sound of this whole part. Notes, timing and clip effects stay in place. Undo with ⌘Z.")
    }
}
