import Testing
import Foundation
import AVFoundation
import SwiftData
@testable import Lumina

@Suite struct StoreTests {
    let asset = photo("a").asset
    func make() throws -> LibraryStore { LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: nil)) }

    @Test func userCorrectionsSurviveReindexing() async throws {
        let s = try make(), box = SecureBox.ephemeral()
        try await s.save([AnalysisResult(asset: asset, completed: .classification, tags: [tag(.dogs)])], box: box)
        try await s.setUserCategory(.dogs, applies: false, asset: asset)
        try await s.save([AnalysisResult(asset: asset, completed: .classification, tags: [tag(.dogs, 0.99), tag(.beaches)])], box: box)
        let p = try #require(try await s.loadIndex(box: box)["a"])
        #expect(p.categories(threshold: 0.3) == [.beaches])
    }
    @Test func ocrIsUnreadableWithoutTheKey() async throws {
        let s = try make(), box = SecureBox.ephemeral()
        try await s.save([AnalysisResult(asset: asset, completed: .ocr, ocr: ("secret words", "en", 1))], box: box)
        #expect(try await s.loadIndex(box: box)["a"]?.ocrText == "secret words")
        #expect(try await s.loadIndex(box: .ephemeral())["a"]?.ocrText == nil)
        try await s.deleteOCRData()
        #expect(try await s.loadIndex(box: box)["a"]?.ocrText == nil)
        #expect(try await s.loadIndex(box: box)["a"]?.stages.contains(.ocr) == false)
    }
    @Test func stagesAccumulateAndEditsInvalidate() async throws {
        let s = try make(), box = SecureBox.ephemeral()
        try await s.save([AnalysisResult(asset: asset, completed: .quality)], box: box)
        try await s.save([AnalysisResult(asset: asset, completed: .visualHash)], box: box)
        #expect(try await s.loadIndex(box: box)["a"]?.stages == [.quality, .visualHash])
        var edited = asset; edited.modificationDate += 100
        try await s.save([AnalysisResult(asset: edited, completed: .quality)], box: box)
        #expect(try await s.loadIndex(box: box)["a"]?.stages == [.quality])
    }
    @Test func indexInvalidationRules() {
        var p = photo("a"); p.stages = IndexingService.required(for: p.asset, options: .init(), hasCLIP: false)
        #expect(IndexingService.missing(for: p.asset, indexed: p, options: .init(), hasCLIP: false).isEmpty)
        #expect(IndexingService.missing(for: p.asset, indexed: p, options: .init(), hasCLIP: true) == .embedding)
        #expect(IndexingService.missing(for: p.asset, indexed: p, options: .init(faces: true), hasCLIP: false) == .faces)
        var edited = p.asset; edited.modificationDate += 100
        #expect(IndexingService.missing(for: edited, indexed: p, options: .init(), hasCLIP: false) == p.stages)
    }
    @Test func checkpoints() async throws {
        let s = try make()
        try await s.saveCheckpoint(stage: "analysis", last: "a", processed: 5, failed: 1)
        try await s.saveCheckpoint(stage: "analysis", last: "b", processed: 9, failed: 1)
        let c = try #require(try await s.checkpoint(stage: "analysis"))
        #expect(c.last == "b" && c.processed == 9)
    }
    @Test func albumsPeopleAndPreferences() async throws {
        let s = try make(), box = SecureBox.ephemeral()
        let album = SmartAlbumInfo(id: UUID(), title: "Pets", rule: .category(.dogs))
        try await s.upsertAlbum(album)
        #expect(try await s.smartAlbums() == [album])
        try await s.deleteAlbum(album.id)
        #expect(try await s.smartAlbums().isEmpty)

        let f1 = FaceInfo(id: UUID(), photoID: "a", box: [0, 0, 1, 1], confidence: 1, groupID: nil, hasEmbedding: true)
        let f2 = FaceInfo(id: UUID(), photoID: "a", box: [0, 0, 1, 1], confidence: 1, groupID: nil, hasEmbedding: true)
        try await s.save([AnalysisResult(asset: asset, completed: .faces, faces: [f1, f2])], box: box)
        try await s.createGroup(name: "One", faceIDs: [f1.id]); try await s.createGroup(name: "Two", faceIDs: [f2.id])
        let groups = try await s.people()
        #expect(groups.count == 2)
        try await s.merge(groups[1].id, into: groups[0].id)
        #expect(try await s.people().first?.faces.count == 2)
        try await s.deleteFaceData()
        #expect(try await s.faceCount() == 0)

        var prefs = Preferences(); prefs.confidenceThreshold = 0.7
        try await s.savePreferences(prefs)
        #expect(try await s.loadPreferences() == prefs)
    }
    @Test func deletingARecordCascades() async throws {
        let container = try LibraryStore.makeContainer(directory: nil)
        let s = LibraryStore(modelContainer: container)
        try await s.save([AnalysisResult(asset: asset, completed: .classification, tags: [tag(.dogs)], ocr: ("x", nil, 1))], box: .ephemeral())
        try await s.remove(assetIDs: ["a"])
        let ctx = ModelContext(container)
        #expect(try ctx.fetchCount(FetchDescriptor<PhotoTag>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<OCRRecord>()) == 0)
    }
    @Test func onDiskStoreReopensThroughMigrationPlan() async throws {
        let dir = URL.temporaryDirectory.appending(path: "lumina-migration-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let box = SecureBox.ephemeral()
        do {
            let s = LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: dir))
            try await s.save([AnalysisResult(asset: asset, completed: .quality)], box: box)
        }
        let again = LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: dir))
        #expect(try await again.loadIndex(box: box)["a"] != nil)
    }
}

@MainActor @Suite struct PermissionTests {
    @Test func deniedShowsNothing() async throws {
        let model = AppModel(deps: try testDeps(MockRepository(access: .denied, assets: [photo("a").asset])))
        await model.bootstrap()
        #expect(model.photos.isEmpty && !model.access.canRead)
    }
    @Test func revokingClearsAndRegrantingRestores() async throws {
        let repo = MockRepository(assets: [photo("a").asset])
        let model = AppModel(deps: try testDeps(repo))
        await model.bootstrap()
        #expect(model.photos.count == 1)
        repo.state.withLock { $0.access = .denied }
        await model.becameActive()
        #expect(model.photos.isEmpty)
        repo.state.withLock { $0.access = .limited }
        await model.becameActive()
        #expect(model.photos.count == 1)
    }
    @Test func limitedAccessDoesNotPruneAnalysis() async throws {
        let repo = MockRepository(access: .limited, assets: [])
        let deps = try testDeps(repo)
        try await deps.store.save([AnalysisResult(asset: photo("unshared").asset, completed: .quality)], box: deps.box)
        let model = AppModel(deps: deps)
        await model.bootstrap()
        #expect(try await deps.store.loadIndex(box: deps.box)["unshared"] != nil)
    }
    @Test func cancelledSystemDeletionKeepsEverything() async throws {
        let repo = MockRepository(assets: [photo("a").asset])
        repo.state.withLock { $0.deletionError = .deletionCancelled }
        let model = AppModel(deps: try testDeps(repo))
        await model.bootstrap()
        #expect(await model.delete(ids: ["a"]) == false)
        #expect(model.photos.count == 1 && model.errorMessage == nil)
    }
}

@MainActor @Suite struct PipelineTests {
    @Test func demoLibraryEndToEnd() async throws {
        let model = AppModel(deps: try testDeps(DemoPhotoRepository()))
        await model.bootstrap()
        let total = model.photos.count
        #expect(total == 32)
        await model.analyze()
        #expect(model.progress.state == .finished)
        #expect(model.photos.allSatisfy { $0.perceptualHash != nil && $0.qualityScore != nil })
        #expect(model.byID["demo-blurry"]?.quality?.isBlurry == true)
        #expect(model.byID["demo-receipt"]?.ocrText?.localizedCaseInsensitiveContains("market") == true)

        let hits = await model.search(QueryParser().parse("coffee"))
        #expect(hits.first?.id == "demo-receipt")

        await model.scanDuplicates()
        let exact = model.duplicates.filter { $0.kind == .exact }
        #expect(exact.count == 1)
        #expect(Set(exact.first?.members.map(\.id) ?? []) == ["demo-dup-a", "demo-dup-b"])
        let burst = model.duplicates.first { $0.members.contains { $0.id == "demo-burst-0" } }
        let burstIDs = Set((burst?.members ?? []).map(\.id))
        #expect(burstIDs.isSuperset(of: ["demo-burst-0", "demo-burst-1", "demo-burst-2"]))

        // Review workflow: confirmed deletion of the non-recommended copy.
        let set = try #require(exact.first)
        let extra = try #require(set.members.first { $0.id != set.recommendedID })
        #expect(await model.delete(ids: [extra.id]))
        #expect(model.photos.count == total - 1)
        #expect(!model.duplicates.contains { $0.kind == .exact })
    }

    @Test func ignoredGroupStaysIgnoredAfterRescan() async throws {
        let model = AppModel(deps: try testDeps(DemoPhotoRepository()))
        await model.bootstrap()
        await model.analyze()
        await model.scanDuplicates()
        let set = try #require(model.duplicates.first { $0.kind == .exact })
        await model.resolve(set, status: "ignored")
        await model.scanDuplicates()
        #expect(!model.duplicates.contains { $0.id == set.id })
    }

    @Test func iCloudOnlyAndCorruptAssetsAreReported() async throws {
        let repo = MockRepository(assets: ["ok-1", "cloud-1", "corrupt-1"].map { photo($0, w: 320, h: 240).asset })
        let model = AppModel(deps: try testDeps(repo))
        model.prefs.ocrEnabled = false
        await model.bootstrap()
        await model.analyze()
        #expect(model.progress.cloudOnly == 1)
        #expect(model.progress.failed >= 1)
        #expect(model.progress.remaining == 0)
    }

    @Test func unchangedAssetsAreNotReprocessed() async throws {
        let deps = try testDeps(DemoPhotoRepository())
        let model = AppModel(deps: deps)
        await model.bootstrap()
        await model.analyze()
        let pending = model.photos.filter { !IndexingService.missing(for: $0.asset, indexed: $0, options: model.options, hasCLIP: false).isEmpty }
        #expect(pending.isEmpty)
    }
}

@Suite struct ExportTests {
    @Test func rendersPlayableVideo() async throws {
        let repo = DemoPhotoRepository()
        let url = try await ExportService.renderMemory(ids: ["demo-scene-0", "demo-scene-1"], repository: repo, music: nil, allowNetwork: false,
                                                       size: CGSize(width: 320, height: 568), secondsPerPhoto: 1) { _ in }
        defer { try? FileManager.default.removeItem(at: url) }
        let d = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(abs(d - 2) < 0.2)
    }
}
