import Testing

@testable import ArclightCore

@Suite struct VersionTests {
    @Test func previewUsesItsOwnLabelEvenWithTheSameRelease() {
        let info = ["ArclightRelease": "0.1.11-beta", "ArclightPreview": "look-2334"]
        let preview = ArclightVersion.Build(info: info)
        #expect(preview.stage == "preview")
        #expect(preview.display == "0.1.11 (preview · look-2334)")
        let publicBuild = ArclightVersion.Build(info: ["ArclightRelease": "0.1.11-beta", "ArclightPreview": ""])
        #expect(publicBuild.preview == nil)
        #expect(publicBuild.display == "0.1.11 (beta)")
    }

    @Test func taggedVersionsPreserveTheFullReleaseName() {
        let beta = ArclightVersion.Build(info: ["ArclightRelease": "0.2.0-beta.2"])
        #expect(beta.release == "0.2.0-beta.2")
        #expect(beta.number == "0.2.0")
        #expect(beta.stage == "beta.2")
        #expect(ArclightVersion.Build(info: ["ArclightRelease": "0.2.0"]).display == "0.2.0")
        let candidate = ArclightVersion.Build(info: ["ArclightRelease": "0.2.0-rc.1"])
        #expect(candidate.stage == "rc.1")
        #expect(candidate.display == "0.2.0 (rc.1)")
        #expect(ArclightVersion.Build(info: [:]).preview == nil)
    }
}
