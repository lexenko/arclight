import Foundation
import Testing

@testable import ArclightCore

struct AudioRoutingTests {
    @Test func estimateMatchesProviderUnitsAndRecordsOnlyClamping() throws {
        for model in AudioCatalog.all where model.kind != .voice {
            for raw: Double? in [nil, 0.01, 1, 2.5, 12.345678, 22.1, 29.7, 30, 180.5, 610] {
                var request = AudioAI.Request(kind: model.kind, prompt: "Test")
                request.model = model.id
                request.duration = raw
                let estimate = try AudioAI.preflight(request)
                let input = AudioCatalog.input(model: model.id, request)
                let sent =
                    input["duration_seconds"]?.double ?? input["seconds_total"]?.double
                    ?? input["music_length_ms"]?.double.map { $0 / 1000 }
                #expect(estimate.seconds == sent)
                #expect(estimate.requestedSeconds == raw)
                #expect(
                    estimate.clampedFrom
                        == raw.flatMap { (model.minSeconds...model.maxSeconds).contains($0) ? nil : $0 })
            }
        }
    }

    @Test func rejectsNonFiniteRequestFieldsBeforeRouting() {
        for value in [Double.nan, .infinity, -.infinity] {
            var voice = AudioAI.Request(kind: .voice, prompt: "Check")
            voice.speed = value
            #expect(throws: ImageAIError.self) { try AudioAI.preflight(voice) }
            var sound = AudioAI.Request(kind: .sfx, prompt: "Check")
            sound.duration = value
            #expect(throws: ImageAIError.self) { try AudioAI.preflight(sound) }
        }
    }

    @Test func requestIdentifiersPreserveExistingJobsAndTolerateExtremeValues() {
        let model = "elevenlabs/sound-effects/v3"
        var request = AudioAI.Request(kind: .sfx, prompt: "  Test cue \n   offline  ")
        request.voice = "test"
        request.speed = 0.6
        request.instrumental = false
        let key = AudioAI.requestHash(request, model: model, seconds: 0.5)
        #expect(key == "9db4ccc7b2e40195d1e321d75e46112aa0c294e34cd7b86a430c9491a0eff952")
        request.prompt = "Test cue offline"
        #expect(AudioAI.requestHash(request, model: model, seconds: 0.5) == key)
        request.speed = .greatestFiniteMagnitude
        let extreme = AudioAI.requestHash(request, model: model, seconds: 0.5)
        #expect(extreme.count == 64 && extreme != key)
        #expect(AudioAI.requestHash(request, model: model, seconds: .greatestFiniteMagnitude) != extreme)
    }
}
