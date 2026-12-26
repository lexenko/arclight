import Testing

@testable import ArclightCore
@testable import ArclightEditor

@Suite struct SoundClipMixTests {
    @Test func acceptsPreciseNumbersWithinSchemaLimits() {
        for parameter in ClipMixParameter.allCases {
            for invalid in ["", "nan", "inf", "1e999", "12x"] {
                #expect(parameter.parse(invalid) == nil)
            }
        }
        #expect(ClipMixParameter.level.parse(" 32,125 ") == 32.125)
        #expect(ClipMixParameter.level.parse("400") == 400)
        #expect(ClipMixParameter.level.parse("400.1") == nil)
        #expect(ClipMixParameter.level.parse("-1") == nil)
        #expect(ClipMixParameter.pan.parse("-100") == -100)
        #expect(ClipMixParameter.pan.parse("101") == nil)
        #expect(ClipMixParameter.fadeIn.parse("-0.001") == nil)
        #expect(ClipMixParameter.fadeOut.parse("0.001") == 0.001)
    }

    @Test func slidersSnapWhileTypedValuesKeepPrecision() {
        #expect(ClipMixParameter.pan.snapped(-2, fps: 24) == 0)
        #expect(ClipMixParameter.pan.parse("-2") == -2)
        #expect(ClipMixParameter.fadeIn.snapped(0.04, fps: 24) == 1.0 / 24)
        #expect(ClipMixParameter.fadeIn.parse("0.04") == 0.04)
    }

    @Test @MainActor func editsTargetOnlySelectedClipAndUndo() throws {
        var scene = Scene(id: "mix", duration: 8)
        var ref = AudioRef(src: "wind.wav")
        scene.audio = ref
        ref.id = "wind"
        scene.sounds = [ref]
        let (doc, project) = try makeDoc(scene: scene)
        defer { project.remove() }
        let key = SoundClipKey.sound(id: "wind")
        doc.editSoundClip(key) { ClipMixParameter.level.apply(37.5, to: &$0) }
        #expect(doc.scene.sound("wind")?.gain == 0.375)
        #expect(doc.scene.audio == scene.audio)
        doc.editSoundClip(.reference) { ClipMixParameter.pan.apply(-1.5, to: &$0) }
        #expect(doc.scene.audio?.pan == -0.015)
        #expect(doc.scene.sound("wind")?.pan == nil)
        doc.undo()
        #expect(doc.scene.audio == scene.audio)
        doc.undo()
        #expect(doc.scene.sound("wind") == ref)
    }

    @Test func neutralControlsClearOverrides() {
        let original = AudioRef(src: "wind.wav")
        var ref = original
        for parameter in ClipMixParameter.allCases {
            parameter.apply(25, to: &ref)
            #expect(parameter.value(in: ref) == 25)
            parameter.apply(parameter.value(in: original), to: &ref)
            #expect(ref == original)
        }
    }
}
