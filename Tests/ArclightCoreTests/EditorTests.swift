import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite(.serialized, .requiresMetal) struct EditorDocumentTests {
    static var scene: ArclightCore.Scene {
        var s = ArclightCore.Scene(id: "s", duration: 4)
        s.nodes = [
            Node(
                id: "title", type: "text",
                props: [
                    "text": .value("Hi"), "x": .value(10),
                    "opacity": .keys([Keyframe(t: 0, v: 0), Keyframe(t: 1, v: 1)]),
                ])
        ]
        return s
    }

    @Test func editUndoRedoAndSave() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        let rev0 = doc.scene.rev

        doc.set("title", "x", 200)
        #expect(doc.scene.node("title")?.props["x"] == .value(200))
        doc.time = 2
        doc.set("title", "opacity", 0.5)
        guard case .keys(let ks)? = doc.scene.node("title")?.props["opacity"] else { Issue.record("not keyed"); return }
        #expect(ks.map(\.t) == [0, 1, 2] && ks[2].v == .number(0.5))

        doc.undo()
        #expect(doc.scene.node("title")?.props["opacity"]?.keyCount == 2)
        doc.redo()
        #expect(doc.scene.node("title")?.props["opacity"]?.keyCount == 3)

        doc.saveNow()
        let disk = try ProjectStore(url: project.url).scene("s")
        #expect(disk.rev == rev0 + 1 && disk.node("title")?.props["x"] == .value(200))
    }

    @Test func gestureCoalescesIntoOneUndo() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        doc.beginGesture()
        for x in stride(from: 10.0, through: 100, by: 10) { doc.set("title", "x", .number(x)) }
        doc.endGesture()
        #expect(doc.scene.node("title")?.props["x"] == .value(100))
        doc.undo()
        #expect(doc.scene.node("title")?.props["x"] == .value(10))
        #expect(!doc.canUndo)
    }

    @Test func liveReloadPicksUpExternalWrites() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        let other = try ProjectStore(url: project.url)
        var s = try other.scene("s")
        s.nodes[0].props["text"] = .value("From the agent")
        Thread.sleep(forTimeInterval: 1.1)
        try other.save(scene: s, summary: "mcp")
        doc.poll()
        #expect(doc.scene.node("title")?.props["text"] == .value("From the agent"))
        doc.undo()
        #expect(doc.scene.node("title")?.props["text"] == .value("Hi"))
    }

    @Test func addDuplicateDeleteLayers() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        doc.addNode("shape", props: ["shape": "ellipse", "width": 100])
        #expect(doc.selection == "ellipse" && doc.scene.node("ellipse") != nil)
        doc.duplicateSelection()
        #expect(doc.selection == "ellipse-2" && doc.scene.nodes.map(\.id) == ["title", "ellipse", "ellipse-2"])
        doc.deleteSelection()
        #expect(doc.scene.node("ellipse-2") == nil && doc.selection == nil)
        #expect(Validator.validate(doc.scene).isEmpty)
    }

    @Test func keyframeNavigationResetAndInOut() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        doc.selection = "title"
        doc.time = 0.5
        doc.jumpKey(forward: true, node: "title", prop: "opacity")
        #expect(doc.time == 1)
        doc.jumpKey(forward: false, node: "title", prop: "opacity")
        #expect(doc.time == 0)
        doc.time = 0.5
        doc.clearAnimation("title", "opacity")
        #expect(doc.scene.node("title")?.props["opacity"] == .value(0.5))
        doc.time = 1
        doc.setInOut(isIn: true)
        doc.time = 3
        doc.setInOut(isIn: false)
        #expect(doc.scene.node("title")?.start == 1 && doc.scene.node("title")?.end == 3)
        doc.clearInOut()
        #expect(doc.scene.node("title")?.start == nil)
    }

    @Test func shuttleZoomSnapCopyPasteRename() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        doc.shuttle(1); doc.shuttle(1); doc.shuttle(1)
        #expect(doc.playing && doc.rate == 4)
        doc.shuttle(-1)
        #expect(doc.rate == -1)
        doc.shuttle(0)
        #expect(!doc.playing)

        doc.time = 2
        let fit = doc.tlVisible
        #expect(fit > doc.scene.duration)
        doc.zoomTimeline(by: 4, anchor: 2)
        let v = doc.tlVisible
        #expect(abs(v - fit / 4) < 1e-9 && doc.tlOffset <= 2 && doc.tlOffset + v >= 2)
        for _ in 0..<500 { doc.setTimelineOffset(doc.tlOffset + 0.5) }
        #expect(doc.tlVisible == v && doc.tlOffset + v <= doc.panLimit + 1e-9 && doc.maxTime > doc.scene.duration)
        doc.setDuration(10)
        #expect(doc.scene.duration == 10 && doc.tlVisible == v)
        doc.zoomToFit(animated: false)
        #expect(abs(doc.tlZoom - 1) < 1e-9 && doc.tlOffset == 0 && doc.tlVisible >= 12)
        doc.zoomTimeline(by: 1 / 1000)
        #expect(doc.tlVisible <= doc.panLimit + 1e-9)

        doc.time = 2
        doc.snapping = true
        #expect(doc.snapTime(1.03, tolerance: 0.1) == 1)
        doc.snapping = false
        #expect(abs(doc.snapTime(1.03, tolerance: 0.1) - 31.0 / 30) < 1e-9)

        doc.selection = "title"
        doc.copySelection()
        doc.paste()
        #expect(doc.selection == "title-2" && doc.scene.nodes.count == 2)

        doc.renameProject("Renamed")
        #expect(try ProjectStore(url: project.url).project.name == "Renamed")

        doc.setProjectCanvas(width: 1080, height: 1920)
        doc.setProjectFPS(60)
        #expect(doc.canvasSize == CGSize(width: 1080, height: 1920) && doc.fps == 60)
        doc.setSceneCanvas([1080, 1080])
        #expect(doc.canvasSize == CGSize(width: 1080, height: 1080))
        doc.renameScene("s", "Intro")
        #expect(doc.scene.name == "Intro")
    }

    @Test func timelineRowsAndBounds() throws {
        let (doc, project) = try makeDoc(scene: Self.scene)
        defer { project.remove() }
        doc.selection = "title"
        let rows = LayerTree.rows(doc.scene, selection: "title", pinned: false)
        #expect(rows.map(\.id) == ["title", "title.opacity"])
        #expect(TL.keyTimes(rows[1]) == [0, 1])
        doc.time = 1
        let n = doc.evaluate().first { $0.node.id == "title" }!
        let b = doc.renderer.localBounds(n)!
        #expect(b.width > 50 && b.height > 50)
    }
}

extension EditorDocumentTests {
    @Test func languageVariantsShareTheSourceAndSurviveReopening() throws {
        var scene = Self.scene
        scene.nodes.append(Node(id: "art", type: "image", props: ["src": .value("art.png")]))
        scene.audio = AudioRef(src: "voice.wav")
        let (doc, folder) = try makeDoc(scene: scene)
        defer { folder.remove() }
        var es = LanguageVariant()
        es.text["Hi"] = "Hola"
        es.images["art.png"] = "arte.png"
        try doc.changeLanguages {
            $0.languages["Spanish"] = es; $0.language = "Spanish"
        }
        #expect(doc.evaluate().map { $0.str("text", "") }.contains("Hola"))
        #expect(doc.evaluate().map { $0.str("src", "") }.contains("arte.png"))
        let reopened = try ProjectStore(url: doc.url)
        #expect(reopened.project.activeVariant == es)
        #expect(reopened.scenes["s"]?.nodes == scene.nodes)
        let media = doc.mediaInventory()
        #expect(media.used.isSuperset(of: ["art.png", "arte.png", "voice.wav"]))
        #expect(!media.used.contains("unused.png"))
        try doc.changeLanguages { $0.language = nil }
        #expect(doc.evaluate().map { $0.str("text", "") }.contains("Hi"))
        #expect(doc.evaluate().map { $0.str("src", "") }.contains("art.png"))
    }

    @Test func lookCardsKeepLandscapeArtworkLegibleInANarrowPanel() {
        #expect(!ChoiceCard.fitsPair(width: 344, portrait: false))
        #expect(ChoiceCard.fitsPair(width: 344, portrait: true))
        #expect(!ChoiceCard.fitsPair(width: 280, portrait: true))
        #expect(ChoiceCard.fitsPair(width: 500, portrait: false))
    }

    @Test func openDirectionOnlyAppliesToBlankFilmsWithoutReferences() throws {
        let (blank, folder) = try makeDoc(scene: ArclightCore.Scene(id: "scene-1", duration: 4))
        defer { folder.remove() }
        var chat = ChatTranscript()
        let note = blank.chatNote()
        let cue = try #require(note.creativeDirection(nil, transcript: chat))
        let single = try #require(note.creativeDirection(nil, transcript: chat, exploreLooks: false))
        let study = ArtDirection.study(for: chat.id)
        #expect(cue.contains(study.alternative))
        #expect(single.contains(study.technique))
        #expect(!single.contains(study.alternative))
        #expect(note.creativeDirection(nil, transcript: chat) == cue)
        #expect(note.creativeDirection(StyleProfile(medium: "Ink"), transcript: chat) == nil)
        let edited = ChatEditorNote(text: "", hasArtwork: true, blankMotionProject: false)
        #expect(edited.creativeDirection(nil, transcript: chat) == nil)
        chat.items = [.init(kind: .choice, text: "", choice: ChatChoice(id: "c", stage: .look, question: "Which?"))]
        #expect(note.creativeDirection(nil, transcript: chat) == nil)
        chat.items = [
            .init(
                kind: .user, text: "Match this",
                attachments: [
                    ChatAttachment(name: "ref.png", kind: .image, path: "ref.png", size: 100)
                ])
        ]
        #expect(note.creativeDirection(nil, transcript: chat) == nil)
        var draft = ArclightCore.Scene(id: "look", duration: 1)
        draft.draft = true
        try blank.store.save(scene: draft)
        #expect(blank.chatNote().creativeDirection(nil, transcript: ChatTranscript()) == nil)
    }

    @Test func automaticDirectionRequiresArtworkAndAVisualStyle() throws {
        let (blank, emptyFolder) = try makeDoc(scene: ArclightCore.Scene(id: "scene-1", duration: 4))
        defer { emptyFolder.remove() }
        let style = StyleProfile(medium: "ink")
        #expect(!blank.chatNote().hasEstablishedLook(style))
        let (doc, folder) = try makeDoc(scene: Self.scene)
        defer { folder.remove() }
        var settings = StyleProfile(name: "Project", avoid: ["titles"], assetStrategy: .freeFirst)
        settings.pipeline = .vector
        #expect(!doc.chatNote().hasEstablishedLook(settings))
        #expect(doc.chatNote().hasEstablishedLook(style))
        var portrait = Self.scene
        portrait.size = [1080, 1920]
        #expect(ChoiceVisual.aspect(doc, scene: portrait) == 9.0 / 16)
    }

    @Test func scheduledTransientIsArmedBetweenDisplayTicks() {
        var ref = AudioRef(src: "tick.wav")
        ref.offset = 1.003
        ref.gain = 0.6
        let clip = AudioClip(ref, fileDuration: 0.008, sceneDuration: 3)
        #expect(clip.envelope(at: 1) == 0)
        #expect(AudioPlayback.scheduledGain(clip, at: 1) == 0.6)
        #expect(AudioPlayback.scheduledGain(clip, at: 1.02) == 0)
        ref.fadeIn = 0.004
        let fading = AudioClip(ref, fileDuration: 0.008, sceneDuration: 3)
        #expect(AudioPlayback.scheduledGain(fading, at: 1) == 0)
        #expect(AudioPlayback.scheduledGain(fading, at: 1.006) > 0)
    }

    @Test func soundNotesKeepTheClickedClipAndTimeInOneDraft() throws {
        var scene = Self.scene
        var sound = AudioRef(src: "shared.wav")
        sound.id = "title"
        sound.offset = 1
        sound.length = 0.5
        scene.sounds = [sound]
        scene.audio = AudioRef(src: "shared.wav")
        let (doc, folder) = try makeDoc(scene: scene)
        defer { folder.remove() }
        let notes = NotePresenter()
        doc.time = 3
        #expect(doc.soundNoteReferences("missing").isEmpty)
        #expect(doc.soundNoteReferences("title").first?.contains("at 3") == false)
        notes.begin(doc.chat, doc.soundNoteReferences("title", at: 1.125))
        notes.request?.entries[0].note = "Softer"
        doc.selectedSound = EditorDocument.sceneAudioId
        notes.dismiss(save: true)
        doc.pinSelectionToChat()
        let text = doc.chat.composedText
        #expect(text.contains("s · Sound title · 1.000s–1.500s · at 1.125s · shared.wav] — Softer"))
        #expect(text.contains("Scene audio"))
        #expect(!text.contains("@title"))
        #expect(doc.chatNote().text.contains("Selected audio: [s · Scene audio"))
    }

    @Test func notesArePerLayerAndPersistInOneDraft() throws {
        let (doc, folder) = try makeDoc(scene: Self.scene)
        defer { folder.remove() }
        ChatSettings.withOverrideURL(doc.url.appendingPathComponent("test-chat.json")) {
            ChatSettings.backend = .codex
            doc.chat.settingsChanged()
        }
        doc.chat.draft = "Apply these together."
        doc.pinSelectionToChat(["title", "photo"])
        doc.chat.annotations[0].note = "Bigger"
        doc.chat.annotations[1].note = "Brighter"
        doc.chat.annotate("“earlier message”")
        let text = doc.chat.composedText
        #expect(text.contains("@title] — Bigger"))
        #expect(text.contains("@photo] — Brighter"))
        #expect(text.contains("“earlier message”"))
        #expect(text.hasSuffix("Apply these together."))
        doc.chat.running = true
        doc.chat.send()
        #expect(doc.chat.queue.first?.text == text)
        #expect(doc.chat.annotations.isEmpty)
    }
}

@Test func distinguishesEditorToolsFromSkillsAndPlainFiles() {
    func origin(_ name: String, _ input: String = "{}") -> ChatToolNames.Origin {
        ChatToolNames.origin(ChatItem(kind: .tool, text: "", tool: name, input: input))
    }
    #expect(origin("scene_apply") == .editor)
    #expect(origin("mcp__unrelated__scene_apply") == .other)
    #expect(origin("read_file", #"{"path":"skills/arclight/SKILL.md"}"#) == .skill)
    #expect(origin("skill_view", #"{"name":"arclight"}"#) == .skill)
    #expect(origin("read_file", #"{"path":"notes.md"}"#) == .other)
}

extension EditorDocumentTests {
    @Test func intensityCanBeUndoneWithoutLosingManualMute() throws {
        var scene = Self.scene
        var part = AudioRef(src: "pad.wav")
        part.id = "pad"
        part.minimumIntensity = .full
        scene.sounds = [part]
        let (doc, folder) = try makeDoc(scene: scene)
        defer { folder.remove() }
        doc.edit(grow: false) { $0.setProp(.scene, "soundIntensity", .value("sparse")) }
        #expect(doc.scene.audibleClips.isEmpty)
        #expect(doc.scene.prop(.scene, "soundIntensity") == .value("sparse"))
        doc.undo()
        #expect(doc.scene.audibleClips == [part])
        doc.redo()
        #expect(doc.scene.audibleClips.isEmpty)
        #expect(doc.scene.sound("pad")?.mute == nil)
    }
}
