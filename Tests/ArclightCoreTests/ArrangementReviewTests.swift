import Foundation
import Testing

@testable import ArclightCore
@testable import ArclightMCP

struct ArrangementReviewTests {
    private func line(
        _ id: String, voice: String = "piano", shift: Double = 0, offset: Double = 0, trim: Double = 0,
        gate: Double = 0.65, frequency: Double = 250, role: String = "music"
    ) throws -> SceneMix.Stem {
        var ref = AudioRef(src: id + ".wav")
        ref.id = id
        ref.offset = offset
        ref.trim = trim
        ref.role = role
        var notes = [[Double]]()
        for i in 0..<12 {
            notes.append([Double(i), role == "music" ? 55 + Double(i % 5) + shift : 0, -17, gate])
        }
        ref.phrase = SoundPhrase(voice: voice, bpm: 150, notes: notes)
        let period = Int(Stereo.rate / frequency)
        let cycle = (0..<period).map { Float(0.09 * sin(2 * Double.pi * Double($0) / Double(period))) }
        let audio = Array(repeating: cycle, count: Int(5 * frequency)).flatMap { $0 }
        return try #require(SceneMix.stem(ref, file: Stereo(l: audio, r: audio), duration: 6))
    }

    private func render(_ stems: [SceneMix.Stem]) -> SceneMix.Rendered {
        SceneMix.Rendered(stems: stems, mix: Stereo(count: 0), missing: [])
    }

    @Test func reportsDoublesUsingAlignedTrimmedNotes() throws {
        let lead = try line("melody")
        let second = try line("double", voice: "pizz", shift: 12, offset: 0.41, trim: 0.4)
        let rendered = render([lead, second])
        let review = try #require(ArrangementReview.inspect(rendered, from: 0, to: 6))
        #expect(review.observations.count == 1)
        #expect(review.observations.first?.contains("11/11") == true)
        #expect(review.observations.first?.contains("octave apart") == true)
        #expect(review.doubleID == "double")
        #expect(ArrangementReview.inspect(rendered, from: 0, to: 2) == nil)
        let project = Scene(id: "room", duration: 6)
        let client = MCPServer(projectPath: nil, audioInput: true)
        let hint = try #require(client.arrangementNotes(project, rendered: rendered, from: 0, to: 6))
        #expect(hint.contains(#""omit":["double"]"#))
        let quiet = MCPServer(projectPath: nil, audioInput: false)
        let note = try #require(quiet.arrangementNotes(project, rendered: rendered, from: 0, to: 6))
        #expect(!note.contains("audio_listen"))
    }

    @Test func separateLinesAndUnavailableNotesAreNotReportedAsDoubles() throws {
        let lead = try line("lead")
        var changes = [try line("answer", offset: 0.08), try line("third", shift: 4)]
        var silent = try line("silent")
        silent.audio = Stereo(count: silent.audio.count)
        changes.append(silent)
        var altered = try line("altered")
        altered.ref.rate = 1.25
        changes.append(altered)
        altered.ref.rate = nil
        altered.ref.loop = true
        changes.append(altered)
        altered.ref.loop = nil
        altered.ref.reverse = true
        changes.append(altered)
        altered.ref.reverse = nil
        altered.ref.phrase = SoundPhrase(voice: "piano", notes: Array(repeating: [], count: 9))
        changes.append(altered)
        for stem in changes {
            #expect(ArrangementReview.inspect(render([lead, stem]), from: 0, to: 6) == nil)
        }
        var partial = render([lead, lead])
        partial.missing = ["missing.wav"]
        #expect(ArrangementReview.inspect(partial, from: 0, to: 6) == nil)
    }

    @Test func heardMusicAndRepeatedBrightAttacksMustCoincide() throws {
        let music = try line("sustain")
        let taps = try line("tap", voice: "wood", frequency: 3000, role: "sfx")
        let dull = try line("thump", voice: "thud", frequency: 80, role: "sfx")
        let both = render([music, taps])
        let result = try #require(ArrangementReview.inspect(both, from: 0.5, to: 5))
        #expect(result.compareMusic)
        #expect(result.observations.first?.contains("10/10") == true)
        #expect(result.start >= 0.5 && result.start + result.duration <= 5)
        let client = MCPServer(projectPath: nil, audioInput: true)
        let hint = try #require(client.arrangementNotes(Scene(id: "s", duration: 6), rendered: both, from: 0, to: 5))
        #expect(hint.contains(#""scope":"music""#) && hint.contains(#""compare":true"#))
        #expect(ArrangementReview.inspect(render([music, dull]), from: 0, to: 6) == nil)
        var silent = music
        silent.audio = Stereo(count: music.audio.count)
        #expect(ArrangementReview.inspect(render([silent, taps]), from: 0, to: 6) == nil)
        #expect(ArrangementReview.inspect(render([taps]), from: 0, to: 6) == nil)
    }

    @Test func synthArticulationRespectsBeatUnitsAndSource() throws {
        let short = try line("short", voice: "strings", gate: 0.4)
        let bowed = try line("bow", voice: "spiccato", gate: 0.4)
        let long = try line("long", voice: "strings", gate: 0.9)
        let r = try #require(ArrangementReview.inspect(render([short]), from: 0, to: 6))
        #expect(r.observations.first?.contains("spiccato") == true)
        for part in [bowed, long] {
            #expect(ArrangementReview.inspect(render([part]), from: 0, to: 6) == nil)
        }
    }
}
