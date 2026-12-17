import Testing
import Foundation
import AVFoundation
@testable import Lumina

private struct VideoRepo: PhotoLibraryRepository {
    let url: URL
    let asset: AssetInfo
    func access() -> LibraryAccess { .full }
    func requestAccess() async -> LibraryAccess { .full }
    func fetchAssets() async throws -> [AssetInfo] { [asset] }
    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        try await AVAssetImageGenerator(asset: AVURLAsset(url: url)).image(at: .zero).image
    }
    func contentHash(for id: String, allowNetwork: Bool) async throws -> String? { nil }
    func originalBytes(for ids: [String]) async -> [String: Int64] { [:] }
    func delete(ids: [String]) async throws {}
    func setFavorite(_ value: Bool, id: String) async throws {}
    func createAlbum(title: String, ids: [String]) async throws {}
    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> { SendableBox(AVPlayerItem(url: url)) }
    func videoAsset(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVAsset> { SendableBox(AVURLAsset(url: url)) }
    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL { url }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func startCaching(ids: [String], maxPixel: Int) {}
    func stopCaching(ids: [String], maxPixel: Int) {}
}

@Suite struct VideoAnalysisTests {
    @Test func samplesAcrossTheWholeVideo() {
        let t = VideoAnalyzer.sampleTimes(duration: 60)
        #expect(t.count == 8 && t.first! < 8 && t.last! > 52)
        #expect(VideoAnalyzer.sampleTimes(duration: 2).count == 2)
        #expect(VideoAnalyzer.sampleTimes(duration: 0) == [0])
    }
    @Test func mergesLabelsAndText() {
        let m = VideoAnalyzer.merge([[("grass", 0.9)], [("dog", 0.8), ("grass", 0.4)]])
        #expect(m.map(\.label) == ["grass", "dog"] && m[0].confidence == 0.9)
        #expect(VideoAnalyzer.mergeText(["SALE\nToday", "sale", "Closed"]) == "SALE\nToday\nClosed")
    }
    @Test func frameVectorsAreRemovedWithTheirVideo() async throws {
        let s = VectorStore(url: nil)
        for id in ["v", "v#1", "v#2", "other"] { try await s.upsert(id: id, vector: [1, 0]) }
        await s.remove(ids: ["v"])
        #expect(await s.allIDs() == ["other"])
    }
    @Test func turningOnSpeechReanalyzesOnlyVideos() {
        let v = photo("v", type: .video), p = photo("p")
        var iv = v; iv.stages = IndexingService.required(for: v.asset, options: .init(), hasCLIP: false)
        var ip = p; ip.stages = IndexingService.required(for: p.asset, options: .init(), hasCLIP: false)
        #expect(IndexingService.missing(for: v.asset, indexed: iv, options: .init(), hasCLIP: false).isEmpty)
        let owed = IndexingService.missing(for: v.asset, indexed: iv, options: .init(speech: true), hasCLIP: false)
        #expect(owed.isSuperset(of: [.speech, .videoContent, .ocr, .classification]))
        #expect(IndexingService.missing(for: p.asset, indexed: ip, options: .init(speech: true), hasCLIP: false).isEmpty)
    }

    /// Text that only appears in the last third of a real encoded video must be searchable.
    @Test func findsTextThatOnlyAppearsLateInAVideo() async throws {
        struct Slides: PhotoLibraryRepository {
            func access() -> LibraryAccess { .full }
            func requestAccess() async -> LibraryAccess { .full }
            func fetchAssets() async throws -> [AssetInfo] { [] }
            func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
                try DemoPhotoRepository.draw(width: 720, height: 720, seed: 1, text: id == "late" ? ["BARCELONA"] : [" "])
            }
            func contentHash(for id: String, allowNetwork: Bool) async throws -> String? { nil }
            func originalBytes(for ids: [String]) async -> [String: Int64] { [:] }
            func delete(ids: [String]) async throws {}
            func setFavorite(_ value: Bool, id: String) async throws {}
            func createAlbum(title: String, ids: [String]) async throws {}
            func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> { throw LuminaError.assetMissing }
            func exportFile(for id: String, allowNetwork: Bool) async throws -> URL { throw LuminaError.assetMissing }
            func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
            func startCaching(ids: [String], maxPixel: Int) {}
            func stopCaching(ids: [String], maxPixel: Int) {}
        }
        let url = try await ExportService.renderMemory(ids: ["early", "early2", "late"], repository: Slides(), music: nil, allowNetwork: false,
                                                       size: CGSize(width: 720, height: 720), secondsPerPhoto: 3) { _ in }
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = photo("v", type: .video).asset
        let store = LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: nil))
        let box = SecureBox.ephemeral()
        let service = IndexingService(repository: VideoRepo(url: url, asset: asset), store: store, box: box,
                                      featurePrints: VectorStore(url: nil), embeddings: VectorStore(url: nil), faceVectors: VectorStore(url: nil))
        try await service.run(assets: [asset], index: [:], options: .init(), classifier: VisionClassifier(), clip: nil, face: nil) { _ in }
        let indexed = try #require(try await store.loadIndex(box: box)["v"])
        #expect(indexed.ocrText?.contains("BARCELONA") == true)
        let hits = SearchEngine.search(QueryParser().parse("barcelona"), in: [indexed], semantic: [:], threshold: 0.3)
        #expect(hits.map(\.id) == ["v"])
    }
}
