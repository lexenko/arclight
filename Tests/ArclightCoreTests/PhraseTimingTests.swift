import Testing

@testable import ArclightCore

struct PhraseTimingTests {
    @Test func cueOrderSurvivesTempoSpeedAndTrim() {
        var ref = AudioRef(src: "part.wav")
        ref.offset = 2
        ref.trim = 0.5
        let clip = AudioClip(ref, fileDuration: 4, sceneDuration: 3)
        let phrase = SoundPhrase(bpm: 120, notes: [[3], [], [1], [2], [3], [6], [5]])
        let cues = phrase.scheduledStarts(in: clip, from: clip.audibleStart, to: clip.audibleEnd, rate: 2)
        #expect(cues == [2.25, 2, 2.25, 2.75])
        #expect(phrase.scheduledStarts(in: clip, from: 2, to: 3, rate: 2, limit: 3) == [2.25])
        #expect(phrase.scheduledStarts(in: clip, from: 2, to: 2).isEmpty)
        #expect(phrase.scheduledStarts(in: clip, from: 3, to: 2).isEmpty)
        #expect(phrase.scheduledStarts(in: clip, from: 2, to: 3, rate: 0).isEmpty)
    }

    @Test func printedSilenceDiffersFromUnavailableTiming() {
        var ref = AudioRef(src: "part.wav")
        ref.phrase = SoundPhrase(notes: [[0], [1], [1], [3]])
        let clip = AudioClip(ref, fileDuration: 4, sceneDuration: 4)
        var stem = SceneMix.Stem(
            id: "part", ref: ref, clip: clip, start: Int(Stereo.rate),
            audio: Stereo(count: Int(Stereo.rate)), isReference: false)
        #expect(stem.writtenStarts == [1, 1])
        stem.start = Int(Stereo.rate * 2)
        #expect(stem.writtenStarts == [])
        stem.ref.reverse = true
        #expect(stem.writtenStarts == nil)
        stem.ref = ref
        stem.ref.pitch = 1
        #expect(stem.writtenStarts == nil)
        stem.ref = ref
        stem.ref.phrase = nil
        #expect(stem.writtenStarts == nil)
    }
}
