import Testing
import Foundation
@testable import Lumina

@Suite struct QueryParserTests {
    let p = QueryParser(calendar: utc, now: day(2026, 12, 17))
    func contains(_ q: SearchQuery, _ d: Date) -> Bool { q.dateRange?.contains(d) ?? false }

    @Test func foodLastMonth() {
        let q = p.parse("Photos of food from last month")
        #expect(q.categories == [.food])
        #expect(q.terms.isEmpty)
        #expect(contains(q, day(2026, 11, 15)) && !contains(q, day(2026, 12, 2)))
    }
    @Test func receiptsFromJanuary() {
        let q = p.parse("Receipts from January")
        #expect(q.categories == [.receipts])
        #expect(contains(q, day(2026, 1, 20)) && !contains(q, day(2025, 1, 20)))
    }
    @Test func city() {
        #expect(p.parse("Pictures taken in New York").location == "New York")
    }
    @Test func favoritesAndYear() {
        let q = p.parse("My favorite photos from 2025")
        #expect(q.favoritesOnly)
        #expect(contains(q, day(2025, 6, 1)) && !contains(q, day(2026, 6, 1)))
    }
    @Test func containing() {
        #expect(p.parse("Screenshots containing passwords").textContains == "passwords")
        #expect(p.parse("Screenshots containing passwords").categories == [.screenshots])
    }
    @Test func lastSummer() {
        let q = p.parse("show me pictures from last summer")
        #expect(contains(q, day(2025, 7, 10)))
    }
    @Test func relativeWords() {
        let q = p.parse("receipts from the last three months")
        #expect(contains(q, day(2026, 10, 10)) && !contains(q, day(2026, 8, 10)))
    }
    @Test func freeText() {
        let q = p.parse("Red cars")
        #expect(q.terms == ["red"])
        #expect(q.categories == [.vehicles])
    }
    @Test func mayIsOnlyAMonthAfterAPreposition() {
        #expect(p.parse("things I may like").dateRange == nil)
        #expect(p.parse("photos from May 2025").dateRange != nil)
    }
    @Test func videos() { #expect(p.parse("videos from 2024").mediaType == .video) }
}

@Suite struct SearchRankingTests {
    let photos = [
        photo("both", tags: [tag(.dogs), tag(.beaches)]),
        photo("dog", tags: [tag(.dogs)]),
        photo("receipt", ocr: "Corner Market TOTAL 16.70"),
        photo("paris", fav: true, place: "Paris, France"),
    ]
    func run(_ s: String, semantic: [String: Float] = [:]) -> [String] {
        SearchEngine.search(QueryParser().parse(s), in: photos, semantic: semantic, threshold: 0.3).map(\.id)
    }
    @Test func moreCategoryMatchesRankFirst() { #expect(run("dogs beach") == ["both", "dog"]) }
    @Test func ocrFallback() { #expect(run("market") == ["receipt"]) }
    @Test func locationIsHardFilter() { #expect(run("photos taken in Paris") == ["paris"]) }
    @Test func favoritesIsHardFilter() { #expect(run("favorites") == ["paris"]) }
    @Test func noMatchIsEmpty() { #expect(run("zeppelin").isEmpty) }
    @Test func semanticSurfacesUntaggedPhoto() { #expect(run("zeppelin", semantic: ["paris": 0.29]) == ["paris"]) }
}

/// Similarities below were measured with the converted CLIP ViT-B/32 model on real photos.
@Suite struct SemanticCutoffTests {
    func run(_ s: String, _ semantic: [String: Float], _ photos: [IndexedPhoto]? = nil) -> [String] {
        let all = photos ?? semantic.keys.map { photo($0) }
        return SearchEngine.search(QueryParser().parse(s), in: all, semantic: semantic, threshold: 0.3).map(\.id)
    }
    @Test func unrelatedPhotosDoNotPadATextMatch() {
        let scores: [String: Float] = ["receipt": 0.282, "car": 0.217, "pasta": 0.215, "beach": 0.210, "cat": 0.208]
        let photos = [photo("receipt", ocr: "Espresso 3.50")] + ["car", "pasta", "beach", "cat"].map { photo($0) }
        #expect(run("espresso", scores, photos) == ["receipt"])
    }
    @Test func queryWithNoRealMatchIsEmpty() {
        #expect(run("zeppelin", ["bridge": 0.213, "cat": 0.204, "beach": 0.201]).isEmpty)
        #expect(run("piano", ["car": 0.224, "flower": 0.207]).isEmpty)
    }
    @Test func keepsSeveralGenuineMatches() {
        #expect(run("zeppelin", ["a": 0.286, "b": 0.282, "c": 0.279, "d": 0.209]) == ["a", "b", "c"])
    }
    @Test func keepsModestScoresWhenTheyAreTheBest() {
        #expect(run("zeppelin", ["a": 0.250, "b": 0.241, "c": 0.222]) == ["a", "b"])
    }
    @Test func dropsMatchesFarBelowTheBest() {
        #expect(run("zeppelin", ["a": 0.311, "b": 0.240]) == ["a"])
    }
    @Test func bestIsMeasuredAfterHardFilters() {
        let photos = [photo("fav", fav: true), photo("other")]
        #expect(run("favorite zeppelin", ["fav": 0.245, "other": 0.310], photos) == ["fav"])
    }
}

@Suite struct VectorStoreTests {
    @Test func cosine() {
        #expect(abs(VectorStore.cosine([1, 0], [1, 0]) - 1) < 1e-6)
        #expect(abs(VectorStore.cosine([1, 0], [0, 1])) < 1e-6)
        #expect(abs(VectorStore.cosine([1, 0], [-1, 0]) + 1) < 1e-6)
        #expect(VectorStore.cosine([0, 0], [1, 0]) == 0)
    }
    @Test func nearestAndRemoval() async throws {
        let s = VectorStore(url: nil)
        try await s.upsert(id: "x", vector: [1, 0, 0]); try await s.upsert(id: "y", vector: [0, 1, 0]); try await s.upsert(id: "z", vector: [0.9, 0.1, 0])
        #expect(await s.search([1, 0, 0], k: 2).map(\.id) == ["x", "z"])
        await s.remove(ids: ["x"])
        #expect(await s.search([1, 0, 0], k: 1).map(\.id) == ["z"])
    }
    @Test func rejectsWrongDimensionsAndNaN() async throws {
        let s = VectorStore(url: nil)
        try await s.upsert(id: "x", vector: [1, 0])
        await #expect(throws: LuminaError.self) { try await s.upsert(id: "y", vector: [1, 0, 0]) }
        await #expect(throws: LuminaError.self) { try await s.upsert(id: "y", vector: [.nan, 0]) }
    }
    @Test func prefilteredSearchFindsPlantedNeighbor() async throws {
        let s = VectorStore(url: nil, exactSearchLimit: 100)
        for i in 0..<8000 { try await s.upsert(id: "r\(i)", vector: (0..<128).map { _ in Float.random(in: -1...1) }) }
        let target = (0..<128).map { _ in Float.random(in: -1...1) }
        try await s.upsert(id: "hit", vector: target)
        #expect(await s.search(target.map { $0 + Float.random(in: -0.1...0.1) }, k: 5).first?.id == "hit")
    }
    @Test func encryptedRoundTrip() async throws {
        let url = URL.temporaryDirectory.appending(path: "vs-\(UUID()).bin")
        defer { try? FileManager.default.removeItem(at: url) }
        let box = SecureBox.ephemeral()
        let a = VectorStore(url: url, box: box)
        try await a.upsert(id: "face-one", vector: [1, 2, 3]); try await a.flush()
        #expect(try Data(contentsOf: url).range(of: Data("face-one".utf8)) == nil)
        #expect(await VectorStore(url: url, box: box).count == 1)
        #expect(await VectorStore(url: url, box: .ephemeral()).count == 0)
    }
}

@Suite struct TokenizerTests {
    @Test func bpeMergesAndPads() throws {
        let dir = URL.temporaryDirectory.appending(path: "tok-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let vocab: [String: Int32] = ["<|startoftext|>": 0, "<|endoftext|>": 1, "cat</w>": 2]
        try JSONEncoder().encode(vocab).write(to: dir.appending(path: "vocab.json"))
        try "#version\nc a\nca t</w>\n".write(to: dir.appending(path: "merges.txt"), atomically: true, encoding: .utf8)
        let t = try CLIPTokenizer(vocabURL: dir.appending(path: "vocab.json"), mergesURL: dir.appending(path: "merges.txt"))
        let ids = t.encode("CAT")
        #expect(ids.count == 77)
        #expect(Array(ids.prefix(3)) == [0, 2, 1])
    }
}
