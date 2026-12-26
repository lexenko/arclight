import Foundation
import ImageIO
import Testing

@testable import ArclightCore

extension DirectorReviewTests {
    @Test func briefGestureBetweenWideSamplesChangesRepairStrip() throws {
        let project = try TempProject("gesture")
        defer { project.remove() }
        var scene = Scene(id: "gesture", duration: 18.4, nodes: [])
        scene.background = .value("#111111")
        try project.store.save(scene: scene, summary: "initial", source: .editor)
        func strip() throws -> Data {
            try DirectorReview.repairStrip(sceneID: scene.id, project: project.url, at: 9.2)
        }
        let before = try strip()
        #expect(try strip() == before)
        var hand = Node(
            id: "hand", type: "shape",
            props: [
                "x": .value(320), "y": .value(240), "shape": .value("rect"), "width": .value(220),
                "height": .value(120), "fill": .value("#ffffff"),
            ])
        hand.start = 10.45
        hand.end = 10.75
        scene.nodes.append(hand)
        try project.store.save(scene: scene, summary: "withdraw", source: .editor)
        let broad = DirectorReview.sampleTimes(duration: scene.duration, fps: 30)
        #expect(!broad.contains { (10.45...10.75).contains($0) })
        #expect(try strip() != before)
    }

    @Test func evidenceIncludesDenseFirstThreeSecondsAndAudioSheetAndTextInventory() throws {
        let project = try TempProject("director-evidence")
        defer { project.remove() }
        let outDir = project.url.appendingPathComponent("evidence-out")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Write a real 4s stereo WAV into project assets/.
        let sampleCount = Int(4.0 * Stereo.rate)
        var stereo = Stereo(count: sampleCount)
        for i in 0..<sampleCount {
            let v = Float(sin(2 * .pi * 220 * Double(i) / Stereo.rate)) * 0.25
            stereo.l[i] = v
            stereo.r[i] = v
        }
        try FileManager.default.createDirectory(at: project.store.assetsURL, withIntermediateDirectories: true)
        try SceneMix.write(stereo, to: project.store.assetsURL.appendingPathComponent("motif.wav"))

        var scene = Scene(
            id: "scene-1", duration: 12,
            nodes: [
                Node(
                    id: "title", type: "text",
                    props: [
                        "text": .value("How do you know what you feel?"),
                        "x": .value(960), "y": .value(540),
                    ])
            ])
        scene.nodes[0].start = 1.0
        scene.nodes[0].end = 5.5
        for i in 0..<4 {
            var layer = Node(id: "entry-\(i)", type: "shape")
            layer.start = 7.5 + Double(i) * 0.1
            scene.nodes.append(layer)
        }
        // A green flash spans only the fourth cell centre (5.25 s) of the 12 s sheet.
        var flash = Node(
            id: "flash", type: "shape",
            props: [
                "width": .value(1920), "height": .value(1080), "x": .value(960), "y": .value(540),
                "fill": .value("#00FF00"),
            ])
        flash.start = 5
        flash.end = 5.5
        scene.nodes.append(flash)
        scene.background = .value("#121418")
        var motif = AudioRef(src: "motif.wav")
        motif.id = "score-bed"
        motif.role = "music"
        motif.offset = 0.2
        scene.sounds = [motif]
        try project.store.save(scene: scene, summary: "initial", source: .editor)

        let request = DirectorRequest(
            brief: "Philosophical essay opening with atmospheric lighting and music.",
            userTurns: ["Philosophical essay opening with atmospheric lighting and music."])
        let evidence = try DirectorReview.renderEvidence(
            sceneID: "scene-1", project: project.url, directory: outDir, request: request)

        #expect(evidence.frameTimes.count <= ContactSheet.maxFrames)
        #expect(evidence.openingFrameCount >= 4)
        #expect(evidence.frameTimes.prefix(evidence.openingFrameCount).allSatisfy { $0 <= 3.0 })
        #expect(evidence.frameTimes.last ?? 0 > 8.0)
        #expect(evidence.framePaths.count == evidence.frameTimes.count)
        for path in evidence.framePaths {
            #expect(FileManager.default.fileExists(atPath: path))
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            #expect(data.count > 100)
        }
        let strip = try #require(evidence.passageSheetPath)
        #expect(evidence.allImagePaths.contains(strip))
        #expect(!evidence.coldReadImagePaths.contains(strip))
        let later = try #require(evidence.laterFramesPath)
        #expect(FileManager.default.fileExists(atPath: later))
        #expect(evidence.coldReadImagePaths.suffix(2).first == later)
        #expect(!evidence.allImagePaths.contains(later))
        let prompt = DirectorReview.coldReadPrompt(evidence: evidence)
        #expect(prompt.contains("later frames in time order"))
        #expect(!prompt.contains(request.brief))
        #expect(evidence.mixReportText.contains("timestamped passage strip"))
        #expect(FileManager.default.fileExists(atPath: strip))
        let sheetPath = try #require(evidence.audioSheetPath)
        #expect(FileManager.default.fileExists(atPath: sheetPath))
        #expect((try Data(contentsOf: URL(fileURLWithPath: sheetPath))).count > 500)
        let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: sheetPath) as CFURL, nil))
        let sheet = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var greenCells = [Int]()
        for i in 0..<8 {
            let cell = try #require(sheet.cropping(to: CGRect(x: 112 + i * 159 + 70, y: 42, width: 12, height: 12)))
            let ctx = try #require(ImageData.context(1, 1))
            ctx.draw(cell, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let green = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)[1]
            if green > 180 { greenCells.append(i) }
        }
        #expect(greenCells == [3])
        #expect(evidence.stems.contains { $0.id == "score-bed" && $0.role == "music" })
        #expect(evidence.audioState.hasMusic)
        #expect(evidence.textNodes.count == 1)
        #expect(evidence.textNodes[0].id == "title")
        #expect(evidence.textNodes[0].text == "How do you know what you feel?")
        #expect(evidence.textNodes[0].start == 1.0)
        #expect(evidence.textNodes[0].end == 5.5)
        #expect(evidence.mixReportText.contains("LUFS"))
        #expect(evidence.analysis.register == .essay)
    }

    @Test func staleSceneRevisionsAreRejected() throws {
        let temp = try TempProject("director-stale")
        defer { temp.remove() }
        var scene = Scene(
            id: "scene-1", duration: 4,
            nodes: [Node(id: "bg", type: "shape", props: ["width": .value(400), "height": .value(200)])])
        try temp.store.save(scene: scene, summary: "v1", source: .editor)
        let savedRev = try temp.store.scene("scene-1").rev
        try DirectorReview.validateRevisions(["scene-1": savedRev], project: temp.url)
        scene.duration = 5
        try temp.store.save(scene: scene, summary: "v2", source: .editor)
        #expect(throws: DirectorReview.Failure.stale) {
            try DirectorReview.validateRevisions(["scene-1": savedRev], project: temp.url)
        }
    }
}
