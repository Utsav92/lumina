import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Lumina

@Suite struct CaptureTests {
    let dir = URL.temporaryDirectory.appending(path: "captures-\(UUID())", directoryHint: .isDirectory)

    func jpeg() throws -> Data {
        let data = NSMutableData()
        let d = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(d, try DemoPhotoRepository.draw(width: 400, height: 300, seed: 9), nil)
        try #require(CGImageDestinationFinalize(d))
        return data as Data
    }

    @Test func savedPhotoAppearsInTheLibraryAndSurvivesRelaunch() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = DemoPhotoRepository()
        let id = try CaptureStore(directory: dir).add(jpeg: jpeg())
        let repo = CombinedPhotoRepository(base: base, captures: CaptureStore(directory: dir))
        let all = try await repo.fetchAssets()
        let asset = try #require(all.first { $0.id == id })
        #expect(asset.width == 400 && asset.height == 300)
        #expect(all.count == (try await base.fetchAssets()).count + 1)
        #expect(try await repo.image(for: id, options: .init(maxPixel: 100, allowNetwork: false)).width == 100)
        #expect(try await repo.contentHash(for: id, allowNetwork: false)?.count == 64)
    }

    @Test func doesNotReachTheSystemLibrary() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let base = DemoPhotoRepository()
        let before = try await base.fetchAssets()
        let id = try CaptureStore(directory: dir).add(jpeg: jpeg())
        #expect(try await base.fetchAssets() == before)
        let repo = CombinedPhotoRepository(base: base, captures: CaptureStore(directory: dir))
        await #expect(throws: LuminaError.self) { try await repo.createAlbum(title: "x", ids: [id]) }
    }

    @Test func favoriteAndDelete() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CaptureStore(directory: dir)
        let id = try store.add(jpeg: jpeg())
        let repo = CombinedPhotoRepository(base: DemoPhotoRepository(), captures: store)
        try await repo.setFavorite(true, id: id)
        #expect(try await store.assets().first?.isFavorite == true)
        try await repo.setFavorite(false, id: id)
        #expect(try await store.assets().first?.isFavorite == false)
        try await repo.delete(ids: [id])
        #expect(try await store.assets().isEmpty)
    }

    func movie() async throws -> URL {
        try await ExportService.renderMemory(ids: ["demo-scene-0", "demo-scene-1"], repository: DemoPhotoRepository(), music: nil, allowNetwork: false,
                                             size: CGSize(width: 320, height: 240), secondsPerPhoto: 1) { _ in }
    }

    @Test func recordedVideoIsStoredAsAVideoAndSurvivesRelaunch() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = try await movie()
        let id = try await CaptureStore(directory: dir).add(videoAt: source)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        let repo = CombinedPhotoRepository(base: DemoPhotoRepository(), captures: CaptureStore(directory: dir))
        let asset = try #require(try await repo.fetchAssets().first { $0.id == id })
        #expect(asset.mediaType == .video)
        #expect(asset.width == 320 && asset.height == 240)
        #expect(abs(asset.duration - 2) < 0.2)
        #expect(try await repo.image(for: id, options: .init(maxPixel: 320, allowNetwork: false)).width > 0)
        #expect(try await repo.contentHash(for: id, allowNetwork: false)?.count == 64)
        #expect((await repo.originalBytes(for: [id])[id] ?? 0) > 0)
        _ = try await repo.videoItem(for: id, allowNetwork: false)
        let shared = try await repo.exportFile(for: id, allowNetwork: false)
        #expect(shared.pathExtension == "mp4")
    }

    @Test func videoFavoriteAndDelete() async throws {
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CaptureStore(directory: dir)
        let id = try await store.add(videoAt: try await movie())
        try store.setFavorite(true, id: id)
        #expect(try await store.assets().first?.isFavorite == true)
        try store.delete(ids: [id])
        #expect(try await store.assets().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    }

    @Test func rejectsAFileThatIsNotAVideo() async throws {
        let fake = URL.temporaryDirectory.appending(path: "\(UUID()).mov")
        try Data("nope".utf8).write(to: fake)
        defer { try? FileManager.default.removeItem(at: fake) }
        await #expect(throws: LuminaError.self) { try await CaptureStore(directory: dir).add(videoAt: fake) }
    }

    @Test func rejectsPathTraversalAndNonImages() throws {
        let store = CaptureStore(directory: dir)
        #expect(throws: LuminaError.self) { try store.delete(ids: ["lumina-capture:../../something"]) }
        #expect(throws: LuminaError.self) { try store.add(jpeg: Data("not an image".utf8)) }
    }

    @MainActor @Test func deletionWarningSaysCapturesArePermanent() throws {
        let model = AppModel(deps: try DependencyContainer.make(inMemory: true))
        let own = "lumina-capture:\(UUID().uuidString)"
        #expect(model.deletionNote(for: [own]).contains("permanently"))
        #expect(!model.deletionNote(for: [own]).contains("Recently Deleted"))
        #expect(model.deletionNote(for: [own, "system"]).contains("Recently Deleted"))
        #expect(!model.deletionNote(for: ["system"]).contains("permanently"))
    }
}
