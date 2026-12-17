import Foundation
import AVFoundation
import CoreGraphics
import os
@testable import Lumina

func photo(_ id: String, date: Date = .now, w: Int = 4000, h: Int = 3000, type: MediaType = .photo, fav: Bool = false,
           shot: Bool = false, lat: Double? = nil, lon: Double? = nil, burst: String? = nil,
           tags: [TagInfo] = [], quality: Double? = nil, phash: UInt64? = nil, ocr: String? = nil, place: String? = nil, bytes: Int64? = nil) -> IndexedPhoto {
    var p = IndexedPhoto(asset: AssetInfo(id: id, creationDate: date, modificationDate: date, width: w, height: h, mediaType: type,
                                          latitude: lat, longitude: lon, isFavorite: fav, isScreenshot: shot, burstID: burst))
    p.tags = tags; p.qualityScore = quality; p.perceptualHash = phash; p.differenceHash = phash
    p.ocrText = ocr; p.locationName = place; p.measuredBytes = bytes
    return p
}

func tag(_ c: PhotoCategory, _ conf: Double = 0.9, label: String? = nil) -> TagInfo {
    TagInfo(label: label ?? c.rawValue, confidence: conf, category: c, isUserAssigned: false)
}

var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return c
}
func day(_ y: Int, _ m: Int, _ d: Int) -> Date { utc.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) ?? .now }

/// Controllable repository for permission and failure-path tests.
final class MockRepository: PhotoLibraryRepository, @unchecked Sendable {
    struct State { var access: LibraryAccess; var assets: [AssetInfo]; var deleted: [String] = []; var deletionError: LuminaError? }
    let state: OSAllocatedUnfairLock<State>
    init(access: LibraryAccess = .full, assets: [AssetInfo] = []) { state = OSAllocatedUnfairLock(initialState: State(access: access, assets: assets)) }
    func access() -> LibraryAccess { state.withLock { $0.access } }
    func requestAccess() async -> LibraryAccess { access() }
    func fetchAssets() async throws -> [AssetInfo] {
        try state.withLock { guard $0.access.canRead else { throw LuminaError.permissionDenied }; return $0.assets }
    }
    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        if id.hasPrefix("cloud") { throw LuminaError.iCloudOnly }
        if id.hasPrefix("corrupt") { throw LuminaError.imageDecodeFailed }
        return try DemoPhotoRepository.draw(width: 320, height: 240, seed: abs(id.count))
    }
    func contentHash(for id: String, allowNetwork: Bool) async throws -> String? { id }
    func originalBytes(for ids: [String]) async -> [String: Int64] { [:] }
    func delete(ids: [String]) async throws {
        try state.withLock {
            if let e = $0.deletionError { throw e }
            $0.deleted += ids; $0.assets.removeAll { ids.contains($0.id) }
        }
    }
    func setFavorite(_ value: Bool, id: String) async throws {}
    func createAlbum(title: String, ids: [String]) async throws {}
    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> { throw LuminaError.assetMissing }
    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL { throw LuminaError.assetMissing }
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func startCaching(ids: [String], maxPixel: Int) {}
    func stopCaching(ids: [String], maxPixel: Int) {}
}

func testDeps(_ repo: any PhotoLibraryRepository) throws -> DependencyContainer {
    let config = AppConfig(isDemo: true, isUITesting: false, isUnitTesting: true,
                           rootDirectory: URL.temporaryDirectory.appending(path: "lumina-tests-\(UUID().uuidString)"))
    return try DependencyContainer.make(config: config, repository: repo, inMemory: true)
}
