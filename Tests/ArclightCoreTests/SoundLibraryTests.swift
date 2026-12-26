import ArclightPrompts
import Foundation
import Testing

@testable import ArclightCore

struct SoundLibraryTests {
    @Test func rankingPreservesTiesAndFiltersWithoutChangingTheNextSearch() throws {
        var first = try #require(SoundLibrary.localItems.first)
        first.id = "first"
        first.title = "Timber"
        first.tags = ["red", "blue"]
        var second = first
        second.id = "second"
        var titled = first
        titled.id = "titled"
        titled.title = "Red timber"
        var other = first
        other.id = "other"
        other.tags = []
        let index = SoundLibrary.SearchIndex([first, other, second, titled])
        let matches = index.matches("red", requireAll: true, fits: { $0.id != "first" })
        #expect(matches == [titled, second])
        #expect(index.matches("red", requireAll: true) == [titled, first, second])
        #expect(index.matches("red", requireAll: false) == [titled, first, second, other])
        #expect(index.matches("", requireAll: true) == [first, other, second, titled])
        #expect(index.matches("the sound of", requireAll: true).isEmpty)
        #expect(index.matches("red amber", requireAll: true).isEmpty)
    }

    @Test func exactIDSearchStillHonorsFilters() async throws {
        let library = SoundLibrary()
        let query = "  FOLEY-WIND  "
        #expect(try await library.search(query, source: .local).map(\.id) == ["foley-wind"])
        #expect(try await library.search(query, maxSeconds: 0, source: .local).isEmpty)
        #expect(try await library.search(query, kind: .music, source: .local).isEmpty)
    }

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

    @Test func naturalLanguageRankingDisambiguatesMisleadingKeywordsAndHonorsIDs() async throws {
        let lib = SoundLibrary()
        let wind = try await lib.search("wind", source: .local)
        #expect(wind.map(\.id) == ["foley-trees"])
        #expect(!wind.contains { $0.id == "foley-wind" })
        let explicitWind = try await lib.search("foley-wind", source: .local)
        #expect(explicitWind.map(\.id) == ["foley-wind"])
        #expect(try await lib.search("film advance", source: .local).contains { $0.id == "foley-wind" })
        #expect(try await lib.search("camera wind", source: .local).contains { $0.id == "foley-wind" })

        let stream = try await lib.search("stream", source: .local)
        #expect(stream.isEmpty)
        #expect(try await lib.search("foley-stream", source: .local).map(\.id) == ["foley-stream"])
        #expect(try await lib.search("pour stream", source: .local).contains { $0.id == "foley-stream" })

        let air = try await lib.search("air", source: .local)
        #expect(air.contains { $0.id == "foley-air" } && air.contains { $0.id == "foley-trees" })
        #expect(!air.contains { $0.id == "foley-fizz" })
        #expect(try await lib.search("foley-fizz", source: .local).map(\.id) == ["foley-fizz"])
        #expect(try await lib.search("air bubbles", source: .local).contains { $0.id == "foley-fizz" })
    }

    @Test func fallbackDescriptionsCoverMissingPaletteWithoutInventingRecordings() throws {
        let localIDs = Set(SoundLibrary.localItems.map(\.id))
        let cases: [(query: String, words: [String])] = [
            ("wind", ["wind", "breeze", "air"]),
            ("breeze", ["wind", "breeze", "air"]),
            ("air", ["wind", "breeze", "air"]),
            ("people", ["people", "crowd"]),
            ("crowd", ["people", "crowd"]),
            ("pool", ["pool"]),
            ("stream", ["stream", "foley-stream"]),
            ("breathing", ["breath", "breathing"]),
        ]
        for item in cases {
            let groups = SoundLibrary.proxyGroups(for: item.query)
            #expect(!groups.isEmpty, "\(item.query)")
            let summary = groups.map(\.summary).joined(separator: " ").lowercased()
            for word in item.words { #expect(summary.contains(word), "\(item.query): \(word)") }
            for group in groups {
                #expect(!group.proxies.isEmpty)
                for proxy in group.proxies {
                    #expect(localIDs.contains(proxy.id), "\(proxy.id)")
                    #expect(!proxy.note.isEmpty)
                }
            }
        }
        let wind = try #require(SoundLibrary.proxyGroups(for: "wind").first)
        #expect(wind.summary.contains("no standalone"))
        #expect(wind.proxies.contains { $0.id == "foley-trees" && $0.note.contains("NOT") })
        #expect(wind.proxies.contains { $0.id == "foley-air" && $0.note.contains("NOT") })
        #expect(wind.offlineHint?.contains("sound_synth {preset:\"wind\"}") == true)
        #expect(wind.offlineHint?.contains("not a recording") == true)

        let people = try #require(SoundLibrary.proxyGroups(for: "people").first)
        #expect(people.summary.contains("no human voice"))
        #expect(people.proxies.allSatisfy { $0.note.contains("NOT") || $0.note.contains("NO") })

        let pool = try #require(SoundLibrary.proxyGroups(for: "pool").first)
        #expect(pool.summary.contains("no swimming pool"))
        #expect(pool.proxies.contains { $0.id == "foley-stream" && $0.note.contains("NOT") })
        #expect(pool.proxies.contains { $0.id == "foley-surf" && $0.note.contains("NOT") })

        let breathing = try #require(SoundLibrary.proxyGroups(for: "breathing").first)
        #expect(breathing.summary.contains("no human breath, breathing"))
        #expect(breathing.proxies.allSatisfy { $0.note.contains("NOT breath") })
        #expect(breathing.offlineHint?.contains("sound_synth {preset:\"breath\"}") == true)
        #expect(breathing.offlineHint?.contains("synthesized, not a recording") == true)
    }
}
