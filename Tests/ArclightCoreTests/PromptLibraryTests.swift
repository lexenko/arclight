import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP
@testable import ArclightPrompts

@Suite struct PromptLibraryTests {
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

    @Test func oneConstitutionWithCraftOnDemand() throws {
        let constitution = ChatPrompt.constitution
        #expect(constitution.split(whereSeparator: \.isWhitespace).count <= 160)
        #expect(Guide.topic("constitution") == constitution)
        for name in ["system", "codex", "mcp"] {
            let message = try #require(MCPServer.promptPreview(name))
            #expect(message.hasPrefix(constitution))
            #expect(message.components(separatedBy: constitution).count == 2)
            #expect(message.split(whereSeparator: \.isWhitespace).count < 600)
            for skill in Guide.skills {
                #expect(ArtDirection.guide.contains("\"\(skill)\""))
                let body = try #require(Guide.topic(skill))
                #expect(!message.contains(body))
            }
        }
        #expect(!Guide.chatInstructions.contains(constitution))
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
            let values = Prompt.text("Studies/" + name).components(separatedBy: "\n")
            #expect(Set(values).count >= 2 && !values.contains(""))
        }
    }
}
