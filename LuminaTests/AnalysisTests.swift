import Testing
import Foundation
import CoreGraphics
@testable import Lumina

@Suite struct ClassificationMappingTests {
    let m = CategoryMapper()
    @Test func compoundLabels() {
        #expect(m.categories(for: "golden_retriever").contains(.dogs))
        #expect(m.categories(for: "sunset_sunrise") == [.sunsets])
        #expect(m.categories(for: "flowers").contains(.flowers))
    }
    @Test func matchesWholeTokensOnly() {
        #expect(!m.categories(for: "education").contains(.cats))
        #expect(!m.categories(for: "scarf").contains(.vehicles))
    }
    @Test func dropsLowConfidence() {
        #expect(m.tags(from: [("dog", 0.05)]).isEmpty)
        #expect(m.tags(from: [("dog", 0.8)]).first?.category == .dogs)
    }
    @Test func thresholdAndCorrections() {
        var p = photo("a", tags: [tag(.dogs, 0.4), tag(.beaches, 0.9)])
        #expect(p.categories(threshold: 0.5) == [.beaches])
        p.tags.append(TagInfo(label: "beaches", confidence: 1, category: .beaches, isUserAssigned: false, isRejected: true))
        p.tags.append(TagInfo(label: "cats", confidence: 1, category: .cats, isUserAssigned: true))
        #expect(p.categories(threshold: 0.3) == [.dogs, .cats])
    }
}

@Suite struct HashingTests {
    @Test func hamming() {
        #expect(PerceptualHash.distance(0, 0) == 0)
        #expect(PerceptualHash.distance(0b1011, 0b0001) == 2)
        #expect(PerceptualHash.distance(0, .max) == 64)
    }
    @Test func deterministic() throws {
        let a = try DemoPhotoRepository.draw(width: 400, height: 300, seed: 42)
        let b = try DemoPhotoRepository.draw(width: 400, height: 300, seed: 42)
        #expect(try PerceptualHash.pHash(a) == PerceptualHash.pHash(b))
        #expect(try PerceptualHash.dHash(a) == PerceptualHash.dHash(b))
    }
    @Test func survivesResizing() throws {
        let a = try DemoPhotoRepository.draw(width: 800, height: 600, seed: 7)
        var px = try QualityAnalyzer.gray(a, width: 400, height: 300)
        let small = px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 400, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        }
        let s = try #require(small)
        #expect(try PerceptualHash.distance(PerceptualHash.pHash(a), PerceptualHash.pHash(s)) <= 10)
    }
    @Test func differentImagesAreFar() throws {
        let a = try DemoPhotoRepository.draw(width: 400, height: 300, seed: 1)
        let b = try DemoPhotoRepository.draw(width: 400, height: 300, seed: 99)
        #expect(try PerceptualHash.distance(PerceptualHash.pHash(a), PerceptualHash.pHash(b)) > 10)
    }
}

@Suite struct DuplicateTests {
    @Test func bandedCandidatesMatchBruteForce() {
        var rng = SystemRandomNumberGenerator()
        var hashes: [UInt64] = []
        for _ in 0..<400 {
            let base = UInt64.random(in: .min ... .max, using: &rng)
            hashes.append(base)
            var near = base
            for _ in 0..<Int.random(in: 0...14) { near ^= 1 << UInt64.random(in: 0..<64, using: &rng) }
            hashes.append(near)
        }
        var brute = Set<[Int]>()
        for i in hashes.indices { for j in (i + 1)..<hashes.count where PerceptualHash.distance(hashes[i], hashes[j]) <= 10 { brute.insert([i, j]) } }
        let banded = Set(DuplicateEngine.hashCandidatePairs(hashes, maxDistance: 10, maxBucket: .max).map { [$0.0, $0.1] })
        #expect(banded == brute)
    }
    @Test func preliminaryFilter() {
        let c = DuplicateEngine.exactCandidates([photo("a"), photo("b"), photo("c", w: 10, h: 10)])
        #expect(c.count == 1)
        #expect(Set(c[0]) == ["a", "b"])
    }
    @Test func exactNeedsMatchingBytes() {
        var a = photo("a"), b = photo("b"), c = photo("c")
        a.contentHash = "x"; b.contentHash = "x"; c.contentHash = "y"
        let sets = DuplicateEngine.exactSets([a, b, c])
        #expect(sets.count == 1)
        #expect(Set(sets[0].members.map(\.id)) == ["a", "b"])
    }
    @Test func featurePrintVetoesHashMatch() {
        let ps = [photo("a", phash: 5), photo("b", phash: 5)]
        #expect(DuplicateEngine.similarSets(ps, prints: [:]).count == 1)
        #expect(DuplicateEngine.similarSets(ps, prints: ["a": [1, 0], "b": [0, 1]]).isEmpty)
    }
    @Test func recommendsFavoriteThenQuality() {
        #expect(DuplicateEngine.recommended([photo("a", quality: 90), photo("b", fav: true, quality: 40)])?.id == "b")
        #expect(DuplicateEngine.recommended([photo("a", quality: 90), photo("b", quality: 40)])?.id == "a")
    }
    @Test func savingsExcludeKeptPhoto() throws {
        let s = try #require(DuplicateEngine.makeSet(.exact, [photo("a", quality: 90, bytes: 100), photo("b", quality: 10, bytes: 70)]) { _, _ in 1 })
        #expect(s.savings == 70)
    }
    @Test func momentsUseTimeAndPlace() {
        let t = Date.now
        let near = [photo("a", date: t, lat: 1, lon: 1, phash: 0), photo("b", date: t + 5, lat: 1, lon: 1, phash: 3)]
        #expect(DuplicateEngine.momentSets(near).count == 1)
        #expect(DuplicateEngine.momentSets([photo("a", date: t, phash: 0), photo("b", date: t + 600, phash: 3)]).isEmpty)
        #expect(DuplicateEngine.momentSets([photo("a", date: t, lat: 1, lon: 1, phash: 0), photo("b", date: t + 5, lat: 40, lon: 1, phash: 3)]).isEmpty)
    }
    @Test func signatureIgnoresOrder() {
        #expect(DuplicateSet.signature(kind: .exact, ids: ["b", "a"]) == DuplicateSet.signature(kind: .exact, ids: ["a", "b"]))
    }
}

@Suite struct QualityTests {
    func metrics(lap: Double = 800, luma: Double = 0.5, noise: Double = 3, mp: Double = 12, aesthetics: Double? = 0.7) -> QualityMetrics {
        QualityMetrics(laplacianVariance: lap, meanLuma: luma, contrast: 0.2, clippedShadows: 0, clippedHighlights: 0, noiseSigma: noise, megapixels: mp, aesthetics: aesthetics)
    }
    @Test func bounded() {
        #expect(metrics(lap: 1e9, noise: 0, mp: 100, aesthetics: 1).score <= 100)
        #expect(metrics(lap: 0, luma: 0, noise: 100, mp: 0, aesthetics: 0).score >= 0)
    }
    @Test func weights() {
        let m = QualityMetrics(laplacianVariance: 1, meanLuma: 0.5, contrast: 0.2, clippedShadows: 0, clippedHighlights: 0, noiseSigma: 18, megapixels: 0, aesthetics: 0)
        #expect(m.score == 20) // only exposure is perfect, and it carries 20%
    }
    @Test func missingAestheticsRedistributes() {
        let m = QualityMetrics(laplacianVariance: 1, meanLuma: 0.5, contrast: 0.2, clippedShadows: 0, clippedHighlights: 0, noiseSigma: 18, megapixels: 0, aesthetics: nil)
        #expect(m.score == 25)
    }
    @Test func explanations() {
        #expect(metrics(luma: 0.1).explanations.contains("Underexposed"))
        #expect(metrics(luma: 0.95).explanations.contains("Overexposed"))
        #expect(metrics(mp: 0.5).explanations.contains("Low resolution"))
        #expect(metrics(lap: 5).explanations.contains("Likely blurred"))
    }
    @Test func blurLowersMeasuredSharpness() throws {
        let sharp = try QualityAnalyzer.measure(DemoPhotoRepository.draw(width: 640, height: 480, seed: 600), originalPixels: 1)
        let soft = try QualityAnalyzer.measure(DemoPhotoRepository.draw(width: 640, height: 480, seed: 600, blur: true), originalPixels: 1)
        #expect(soft.laplacianVariance < sharp.laplacianVariance / 3)
    }
}

@Suite struct VisionIntegrationTests {
    @Test func ocrReadsReceipt() async throws {
        let img = try DemoPhotoRepository.draw(width: 900, height: 1200, seed: 1, text: ["CORNER MARKET", "Receipt", "Coffee beans   12.50", "TOTAL   16.70"])
        let r = try await TextRecognizer.recognize(img)
        #expect(r.text.localizedCaseInsensitiveContains("corner market"))
        #expect(DocumentClassifier.classify(r.text) == .receipt)
    }
    @Test func entities() {
        let e = TextEntities.detect(in: "Write hello@example.com or visit https://example.com or call (415) 555-0132 on March 3, 2026")
        #expect(e.emails == ["hello@example.com"])
        #expect(e.urls == ["https://example.com"])
        #expect(!e.phones.isEmpty)
        #expect(!e.dates.isEmpty)
    }
    @Test func classifierRuns() async throws {
        let img = try DemoPhotoRepository.draw(width: 512, height: 512, seed: 3)
        _ = try await VisionClassifier().classify(img)
    }
}

@Suite struct DBSCANTests {
    @Test func twoClustersAndNoise() {
        let v: [[Float]] = [[1, 0, 0], [0.99, 0.05, 0], [0.98, 0.1, 0], [0, 1, 0], [0.05, 0.99, 0], [0, 0, 1]]
        let l = DBSCAN.cluster(vectors: v, minSimilarity: 0.95, minPoints: 2)
        #expect(l[0] == l[1] && l[1] == l[2])
        #expect(l[3] == l[4])
        #expect(l[0] != l[3])
        #expect(l[5] == nil)
    }
    @Test func empty() { #expect(DBSCAN.cluster(vectors: [], minSimilarity: 0.5, minPoints: 2).isEmpty) }
}
