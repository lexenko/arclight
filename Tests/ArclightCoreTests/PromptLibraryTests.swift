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
            for keyword in ["spiccato", "violins", "horn", "sound_sketch", #"scope:"music""#, #"role:"music""#] {
                #expect(guide.contains(keyword), "Missing \(keyword)")
            }
        }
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
