import XCTest
@testable import Lumina

/// Synthetic 100k-item measurements of the in-memory algorithms. These don't include
/// PhotoKit I/O or model inference.
final class PerformanceTests: XCTestCase {
    static let library: [IndexedPhoto] = (0..<100_000).map { i in
        photo("p\(i)", date: Date(timeIntervalSince1970: Double(i) * 600), tags: [tag(PhotoCategory.allCases[i % 21], 0.8)],
              quality: Double(i % 100), phash: UInt64.random(in: .min ... .max), bytes: 2_000_000)
    }
    private var options: XCTMeasureOptions { let o = XCTMeasureOptions(); o.iterationCount = 3; return o }

    func testSearch100k() {
        let photos = Self.library, q = QueryParser().parse("beach dogs")
        measure(options: options) { _ = SearchEngine.search(q, in: photos, semantic: [:], threshold: 0.3) }
    }
    func testSmartAlbum100k() {
        let photos = Self.library
        let rule = AlbumRule.all([.category(.nature), .minQuality(80)])
        measure(options: options) { _ = photos.filter { rule.matches($0, threshold: 0.3) } }
    }
    func testDuplicateCandidates100k() {
        let hashes = Self.library.map { $0.perceptualHash ?? 0 }
        let o = XCTMeasureOptions(); o.iterationCount = 1
        measure(options: o) { _ = DuplicateEngine.hashCandidatePairs(hashes, maxDistance: 6, maxBucket: 4096) }
    }
    func testVectorSearch100k() {
        let store = VectorStore(url: nil)
        let ready = expectation(description: "filled")
        Task {
            var rng = SystemRandomNumberGenerator()
            for i in 0..<100_000 {
                try? await store.upsert(id: "v\(i)", vector: (0..<512).map { _ in Float(Int8.random(in: -127...127, using: &rng)) })
            }
            ready.fulfill()
        }
        wait(for: [ready], timeout: 240)
        let q = (0..<512).map { _ in Float.random(in: -1...1) }
        measure(options: options) {
            let done = expectation(description: "search")
            Task { _ = await store.search(q, k: 100); done.fulfill() }
            wait(for: [done], timeout: 30)
        }
    }
}
