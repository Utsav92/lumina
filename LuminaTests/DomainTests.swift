import Testing
import Foundation
@testable import Lumina

@Suite struct AlbumRuleTests {
    let p = photo("a", date: day(2025, 6, 1), fav: true, tags: [tag(.nature)], quality: 85, ocr: "Trail map", place: "Yosemite, California")
    func m(_ r: AlbumRule) -> Bool { r.matches(p, threshold: 0.3, now: day(2026, 6, 1), calendar: utc) }
    @Test func theExampleFromTheSpec() {
        #expect(m(.all([.category(.nature), .location("California"), .dateBetween(day(2025, 1, 1), day(2025, 12, 31)), .minQuality(80)])))
    }
    @Test func or() { #expect(m(.any([.category(.food), .favorite]))) }
    @Test func exclusion() { #expect(!m(.all([.favorite, .not(.category(.nature))]))) }
    @Test func emptyAllMatchesNothing() { #expect(!m(.all([]))) }
    @Test func onThisDay() { #expect(m(.onThisDay)) }
    @Test func ocrAndMedia() {
        #expect(m(.textContains("trail"))); #expect(!m(.media(.video)))
    }
    @Test func codableRoundTrip() throws {
        let r = AlbumRule.all([.category(.nature), .not(.any([.favorite, .person(UUID())]))])
        #expect(try JSONDecoder().decode(AlbumRule.self, from: JSONEncoder().encode(r)) == r)
    }
}

@Suite struct CleanupTests {
    @Test func noDoubleCounting() {
        let shot = photo("s", shot: true, bytes: 500)
        let keep = photo("k", shot: true, quality: 99, bytes: 500)
        let set = DuplicateSet(kind: .exact, members: [.init(id: "k", similarity: 1), .init(id: "s", similarity: 1)], recommendedID: "k", savings: 500)
        let plan = CleanupPlanner.plan(photos: [shot, keep], duplicates: [set])
        #expect(plan.candidates[.exact] == ["s"])
        #expect(Set(plan.candidates[.screenshots] ?? []) == ["s", "k"])
        #expect(plan.attributedBytes[.exact] == 500)
        #expect(plan.attributedBytes[.screenshots] == 500) // only "k"; "s" is already counted
        #expect(plan.totalReclaimable == 1000)
    }
    @Test func largeVideos() {
        let plan = CleanupPlanner.plan(photos: [photo("big", type: .video, bytes: 300_000_000), photo("small", type: .video, bytes: 1000)], duplicates: [])
        #expect(plan.candidates[.largeVideos] == ["big"])
    }
    @Test func measuredSizeBeatsEstimate() {
        #expect(photo("a", bytes: 123).bytes == 123)
        #expect(photo("a").bytes == 3_000_000)
    }
}

@Suite struct MemoryTests {
    @Test func splitsOnTimeAndDistance() {
        let t = day(2025, 7, 1)
        let e = MemoryBuilder.events([photo("a", date: t, lat: 48.8, lon: 2.3), photo("b", date: t + 3600, lat: 48.8, lon: 2.3),
                                      photo("c", date: t + 7200, lat: 35.6, lon: 139.7), photo("d", date: t + 10 * 86_400)])
        #expect(e.map { $0.map(\.id) } == [["a", "b"], ["c"], ["d"]])
    }
    @Test func suppressesNearDuplicates() {
        #expect(MemoryBuilder.bestPhotos([photo("a", quality: 90, phash: 0), photo("b", quality: 80, phash: 1), photo("c", quality: 70, phash: .max)]).map(\.id).sorted() == ["a", "c"])
    }
    @Test func templateNeverInventsAPlace() {
        let t = MemoryBuilder.template([photo("a", date: day(2025, 7, 10))], calendar: utc)
        #expect(t.title.hasPrefix("Moments from"))
    }
}

@Suite struct AssistantTests {
    @Test(arguments: [
        ("Find all my beach photos.", AssistantAction.showSearch("Find all my beach photos.")),
        ("How many duplicate photos do I have?", .showDuplicates),
        ("Find photos that are blurry.", .showLowQuality),
        ("Show me my largest videos.", .showLargestVideos),
        ("Create a memory from my trip to London.", .proposeMemory(query: "my trip to London")),
        ("Create an album of my best nature pictures.", .proposeSmartAlbum(title: "My Best Nature Pictures", query: "my best nature pictures")),
    ])
    func parses(input: String, expected: AssistantAction) { #expect(CommandParser.parse(input) == expected) }
    @Test func deleteRequestsOnlyEverSearch() {
        guard case .showSearch = CommandParser.parse("delete all my photos") else { Issue.record("must not map to anything else"); return }
    }
    @Test func rejectsInvalidParameters() {
        #expect(CommandParser.validate(.showSearch("   ")) == nil)
        #expect(CommandParser.validate(.proposeSmartAlbum(title: String(repeating: "x", count: 200), query: "a")) == nil)
    }
    @Test func mutationsNeedConfirmation() {
        #expect(AssistantAction.proposeMemory(query: "x").needsConfirmation)
        #expect(!AssistantAction.showDuplicates.needsConfirmation)
    }
}

@MainActor @Suite struct RouterTests {
    @Test func deepLinks() throws {
        let r = AppRouter()
        #expect(r.handle(try #require(URL(string: "lumina://search?q=beach"))))
        #expect(r.paths[.home] == [.search("beach")])
        #expect(r.handle(try #require(URL(string: "lumina://duplicates"))))
        #expect(r.section == .cleanup)
        #expect(!r.handle(try #require(URL(string: "https://example.com"))))
    }
    @Test func pathsSurviveSectionSwitches() {
        let r = AppRouter()
        r.open(.places, in: .discover)
        r.section = .library
        r.section = .discover
        #expect(r.paths[.discover] == [.places])
    }
}

@Suite struct SyncPayloadTests {
    @Test func sensitiveRulesNeverLeaveTheDevice() {
        let albums = [SmartAlbumInfo(id: UUID(), title: "ok", rule: .category(.food)),
                      SmartAlbumInfo(id: UUID(), title: "person", rule: .all([.favorite, .person(UUID())])),
                      SmartAlbumInfo(id: UUID(), title: "text", rule: .not(.textContains("passport")))]
        #expect(SyncService.payload(prefs: Preferences(), albums: albums).albums.map(\.title) == ["ok"])
    }
}
