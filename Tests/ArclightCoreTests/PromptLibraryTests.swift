import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP
@testable import ArclightPrompts

@Suite struct PromptLibraryTests {
    @Test func compositionGuideDistinguishesPerformanceFromTimingAndEffects() throws {
        let score = try #require(Guide.topic("music"))
        #expect(score == Guide.topic("scoring"))
        let server = MCPServer(projectPath: nil)
        for guide in [score, server.soundBrief(), try #require(Guide.topic("sound"))] {
            for keyword in [#"query:"instruments""#, "sound_sketch", #"scope:"music""#, #"role:"music""#] {
                #expect(guide.contains(keyword), "Missing \(keyword)")
            }
        }
        for name in ["spiccato", "violins", "horn", "flute", "marimba", "organ", "guitar", "harmonica", "kalimba"] {
            #expect(score.contains(name))
            #expect(!server.soundBrief().contains(name))
        }
    }

    @Test func offlineInstrumentSearchCoversTheEditorPaletteWithoutSuggestingASelectedEnsemble() async throws {
        try await offPool {
            let server = MCPServer(projectPath: nil)
            let all = try server.toolText("sound_search", ["query": "instruments", "source": "local"])
            #expect(all.contains("sound_phrase") && !all.contains("sound_import"))
            let fields = MCPServer.performanceFields["voice"]?["description"]?.string ?? ""
            let palette = SoundPhrase(voice: "piano", notes: []).voiceFamilies.flatMap(\.names)
            for id in palette {
                #expect(all.contains(id + " "), "Missing \(id) in the local catalog")
                #expect(fields.contains(id + " "), "Missing \(id) in the tool schema")
            }
            let marimba = try server.toolText("sound_search", ["query": "marimba", "source": "local"])
            #expect(marimba.contains("marimba 40.9–96"))
            #expect(!marimba.contains("upright") && !marimba.contains("Paid path"))
            let wind = try server.toolText("sound_search", ["query": "bassoon", "source": "local"])
            #expect(wind.contains("bassoon 38–67"))
            #expect(!wind.contains("arco"))
            #expect(SoundLibrary.editableVoices(for: "marimba") != nil)
            #expect(SoundLibrary.editableVoices(for: "keys") == nil)
            #expect(SoundLibrary.editableVoices(for: "wooden chair") == nil)
            for (name, voice) in [("electric guitar", "guitar"), ("pulse lead", "lead"), ("synth bass", "synthbass")] {
                let match = try #require(SoundLibrary.editableVoices(for: name))
                #expect(match.contains("Synthesized MIDI: " + voice + " "))
                #expect(!match.contains("Recorded MIDI"))
            }
            #expect(SoundLibrary.gestureHint(for: "strings", items: [])?.contains("spiccato") == true)
            #expect(SoundLibrary.gestureHint(for: "short chalk stroke", items: []) == nil)
        }
    }

    @Test func acousticSearchKeepsTheRequestedFamilyAndAvoidsNetworkFallback() throws {
        let guitars = try #require(SoundLibrary.editableVoices(for: "guitar"))
        #expect(guitars.contains("nylon 40–84") && guitars.contains("steel 40–84") && guitars.contains("guitar 40–84"))
        let acoustic = try #require(SoundLibrary.editableVoices(for: "acoustic guitars"))
        #expect(acoustic.contains("nylon 40–84") && acoustic.contains("steel 40–84"))
        #expect(!acoustic.contains("electric") && !acoustic.contains("arco"))
        for (term, id) in [
            ("steel-string guitar", "steel"), ("classical guitar", "nylon"), ("nylon string guitar", "nylon"),
            ("tenor saxophone", "sax"), ("vibes", "vibraphone"), ("thumb piano", "kalimba"),
            ("chromatic harmonica", "harmonica"),
        ] {
            let match = try #require(SoundLibrary.editableVoices(for: term))
            #expect(match.contains("Stereo MIDI: " + id + " "))
            #expect(!match.contains("Synthesized MIDI"))
            #expect(!match.contains("electric") && !match.contains("spiccato") && !match.contains("upright"))
        }
        #expect(SoundLibrary.editableVoices(for: "guitar case closing") == nil)
        #expect(SoundLibrary.gestureHint(for: "steel door", items: [])?.contains("steel 40") != true)
        #expect(SoundLibrary.gestureHint(for: "nylon jacket", items: [])?.contains("nylon 40") != true)
        #expect(SoundLibrary.editableVoices(for: "electric guitar")?.contains("steel") == false)
    }

    @Test func eachPublishedTopicResolvesWithinTheLibrary() throws {
        let names = Guide.topicNames
        #expect(Set(names).count == names.count)
        for name in names {
            let body = try #require(MCPServer.promptPreview(name), "Missing topic \(name)")
            #expect(!body.isEmpty, "Empty topic \(name)")
        }
        #expect(Guide.topic("../../Constitution") == nil)
        #expect(Guide.topic("timing,unknown") == nil)
        #expect(Guide.topic("color") == Guide.topic("colour"))
        #expect(Guide.topic("critique,timing,critique") == Guide.topic("critique,timing"))
    }

    @Test func constitutionIsOrderedAndIndividuallyReadable() throws {
        let identity = try #require(MCPServer.promptPreview("identity"))
        let principles = try #require(MCPServer.promptPreview("principles"))
        #expect(identity == ChatPrompt.identity)
        #expect(principles == ChatPrompt.principles)
        #expect(identity.split(whereSeparator: \.isWhitespace).count <= 90)
        #expect(principles.split(whereSeparator: \.isWhitespace).count <= 280)
        #expect(ChatPrompt.constitution == identity + "\n\n" + principles)
        #expect(Guide.topic("constitution") == ChatPrompt.constitution)
        #expect(Guide.topic("constitution,principles,identity") == ChatPrompt.constitution)
        #expect(Guide.all.components(separatedBy: identity).count == 2)
        #expect(Guide.all.components(separatedBy: principles).count == 2)
    }

    @Test func oneConstitutionWithCraftOnDemand() throws {
        let constitution = ChatPrompt.constitution
        let perception = try #require(Guide.topic("perception"))
        for name in ["system", "codex", "mcp"] {
            let message = try #require(MCPServer.promptPreview(name))
            #expect(message.hasPrefix(constitution))
            #expect(message.components(separatedBy: ChatPrompt.identity).count == 2)
            #expect(message.components(separatedBy: ChatPrompt.principles).count == 2)
            #expect(!message.contains(perception))
            #expect(message.split(whereSeparator: \.isWhitespace).count < 600)
            for skill in Guide.skills {
                #expect(ArtDirection.guide.contains("\"\(skill)\""))
                let body = try #require(Guide.topic(skill))
                #expect(!message.contains(body))
            }
        }
        #expect(!Guide.chatInstructions.contains(ChatPrompt.identity))
        #expect(!Guide.chatInstructions.contains(ChatPrompt.principles))
    }

    @Test func perceptionGuidanceIsSharedAndResearchLoadsOnDemand() throws {
        let index = try #require(Guide.topic("perception"))
        let all = Guide.all
        #expect(all.components(separatedBy: index).count == 2)
        for topic in ["art_direction", "direction", "critique", " critique ", "storyboard,perception,critique"] {
            let intro = try #require(Guide.topic(topic))
            #expect(intro.components(separatedBy: index).count == 2)
            for key in Guide.knowledge {
                let body = try #require(Guide.topic(key))
                #expect(!intro.contains(body))
            }
        }
        #expect(Guide.topic("perception,../attention") == nil)
        #expect(Guide.topic("attention,unknown") == nil)
    }

    @Test func knowledgeIndexesRouteToDistinctChapters() throws {
        let all = Guide.all
        for (name, chapters) in Guide.knowledgeSections {
            let index = try #require(Guide.topic(name))
            for key in chapters {
                let chapter = try #require(Guide.topic(key))
                #expect(index.contains("\"\(key)\""))
                #expect(!index.contains(chapter))
                #expect(chapter.contains("](https://"))
                #expect(chapter.contains("## Try it"))
                #expect(all.components(separatedBy: chapter).count == 2)
                let combined = try #require(Guide.topic("critique,\(name),\(key),\(key)"))
                #expect(combined.components(separatedBy: chapter).count == 2)
                #expect(combined.components(separatedBy: index).count == 2)
            }
        }
        #expect(Guide.topic("composition,../framing") == nil)
        #expect(Guide.topic("composition,unknown") == nil)
    }

    @Test func projectDataCannotInsertAdditionalTemplateSlots() {
        let path = "/{{art}}/{{workflow}}.arclight"
        let system = ChatPrompt.system(instructions: "{{constitution}}", projectPath: path)
        #expect(system.contains(path))
        #expect(system.contains("{{constitution}}"))
        #expect(Prompt.expand("{{a}} {{b}} {{a}}", ["a": "{{b}}", "b": "x"]) == "{{b}} x {{b}}")
    }

    @Test func explorationHasAlternatives() {
        #expect(ArtDirection.media.count >= 2)
        #expect(ArtDirection.media.allSatisfy { !$0.isEmpty && !$0.contains("") })
        for name in ["viewpoints", "lighting", "colours", "stories", "actions"] {
            let values = Prompt.text("Practice/Library/Studies/" + name).components(separatedBy: "\n")
            #expect(Set(values).count >= 2 && !values.contains(""))
        }
    }
}
