import Testing

@testable import ArclightCore
@testable import ArclightEditor

struct SoundInspectorFieldsTests {
    private func fields(_ query: String = "", reference: Bool = false, loop: Bool = false) -> SoundInspectorFields {
        SoundInspectorFields(isReference: reference, looping: loop, query: query)
    }

    @Test func everyControlHasOneEditorAndKeepsItsSchemaOrder() throws {
        for reference in [true, false] {
            let result = fields(reference: reference)
            let all = try #require(result.root?.subSchema?.fields).map(\.name)
            #expect(result.root?.name == (reference ? "audio" : "sounds"))
            #expect(result.showsIntensity == !reference)
            #expect(result.showsAudition && result.showsTiming && result.showsToneAndSpace)
            #expect(result.parameters == [.level, .pan, .fadeIn, .fadeOut])
            #expect(result.source.map(\.name) == ["src"])
            #expect(result.timing.map(\.name) == ["offset", "trim", "length"])
            let dedicated =
                ["role", "mute", "loop", "src", "id", "minimumIntensity"]
                + result.parameters.map(\.rawValue) + result.timing.map(\.name)
            #expect(result.advanced.map(\.name) == all.filter { !dedicated.contains($0) })
            #expect(fields(reference: reference, loop: true).timing.map(\.name) == ["offset", "trim"])
        }
    }

    @Test func matchesCustomKeywordsAndFieldDescriptions() {
        #expect(fields("volume").parameters == [.level])
        #expect(fields("envelope").parameters == [.fadeIn, .fadeOut])
        #expect(fields("left").parameters == [.pan])
        #expect(fields("preview").showsAudition)
        #expect(fields("leave out of exports").showsAudition)
        #expect(fields("nudge").showsTiming)
        #expect(fields("crossfade").showsTiming)
        #expect(fields("warm").showsToneAndSpace)
        #expect(fields("sidechain").showsDuckingHelp && fields("sidechain").showsAdvanced)
        #expect(fields("duck").advanced.map(\.name) == ["duck"])
        #expect(!fields("unknown field").showsAdvanced)
        #expect(fields("unknown field").parameters.isEmpty)
    }
}
