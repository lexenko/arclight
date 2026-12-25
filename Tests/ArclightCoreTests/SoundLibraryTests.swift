import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore

struct SoundLibraryTests {
    @Test func fullLocalPaletteAndFamiliesCoverEveryItem() {
        let items = SoundLibrary.localItems
        #expect(items.count == 59)
        #expect(Set(items.map(\.id)).count == 59)
        #expect(items.filter { $0.id.hasPrefix("motion-") }.count == 5)
        #expect(items.filter { $0.id.hasPrefix("foley-") }.count == 54)
        let counts = SoundLibrary.familyCounts(items)
        #expect(counts.reduce(0) { $0 + $1.count } == 59)
        #expect(counts.filter { $0.count > 0 }.count == SoundLibrary.localFamilies.count)
        for family in SoundLibrary.localFamilies {
            #expect(family.ids.allSatisfy { id in items.contains { $0.id == id } }, "\(family.name)")
        }
        for row in items {
            #expect(SoundLibrary.family(of: row.id) != nil, "\(row.id)")
        }
    }

    @Test func proxyHelperIsCuratedTruthfulAndNeverInventsIds() {
        let localIDs = Set(SoundLibrary.localItems.map(\.id))
        let chalk = SoundLibrary.proxyGroups(for: "chalk")
        #expect(chalk.first?.summary.contains("no chalk") == true)
        #expect(chalk.first?.proxies.map(\.id) == ["foley-pencil", "foley-stone", "foley-sift"])
        let bowl = SoundLibrary.proxyGroups(for: "singing bowl")
        #expect(bowl.first?.proxies.contains { $0.id == "foley-tension" } == true)
        for group in SoundLibrary.soundProxyGroups {
            #expect(!group.terms.isEmpty && !group.proxies.isEmpty)
            for proxy in group.proxies {
                #expect(localIDs.contains(proxy.id), "\(proxy.id)")
                #expect(!proxy.note.isEmpty)
            }
        }
        #expect(SoundLibrary.proxyGroups(for: "unrelatedword").isEmpty)
        #expect(SoundLibrary.proxies(for: "slate").map(\.id) == ["foley-pencil", "foley-stone", "foley-sift"])
        let loop = SoundLibrary.proxyGroups(for: "viscous loop")
        #expect(loop.count == 2)
        #expect(loop.contains { $0.terms.contains("loop") } && loop.contains { $0.terms.contains("viscous") })
    }

    @Test func gestureBanksAreDiscoverableOutsideThe59ItemList() {
        #expect(SoundLibrary.gestureBanks.map(\.id) == ["keys", "trace"])
        #expect(SoundLibrary.gestureBankMatches(for: "keys").map(\.id) == ["keys"])
        #expect(SoundLibrary.gestureBankMatches(for: "trace").map(\.id) == ["trace"])
        #expect(SoundLibrary.gestureBankMatches(for: "chalk").isEmpty)
        #expect(SoundLibrary.gestureHint(for: "", items: SoundLibrary.localItems) != nil)
        #expect(SoundLibrary.gestureHint(for: "motion", items: []) != nil)
        #expect(SoundLibrary.gestureHint(for: "chalk", items: []) == nil)
        let hints = SoundLibrary.gestureHintText
        #expect(hints.contains("keys") && hints.contains("trace"))
        #expect(hints.contains("sound_fit") && hints.contains("audio_listen"))
        for bank in SoundLibrary.gestureBanks {
            #expect(bank.usage.contains("sound_fit") && bank.usage.contains("audio_listen"))
            let file = GestureRecording(rawValue: bank.id)?.asset
            #expect(file.map { FileManager.default.fileExists(atPath: $0.path) } == true, "\(bank.id)")
        }
    }

    @Test func wordNormalizationMatchesLocalRankingRules() {
        #expect(SoundLibrary.words("Chalk strokes!") == ["chalk", "stroke"])
        #expect(SoundLibrary.words("The sound of rain") == ["rain"])
        #expect(SoundLibrary.words("motion motion") == ["motion"])
        #expect(SoundLibrary.proxyGroups(for: "Squeaks").first?.summary.contains("chalk") == true)
    }
}
