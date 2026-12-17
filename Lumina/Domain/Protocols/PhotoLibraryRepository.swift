import Foundation
import CoreGraphics
import AVFoundation

struct ImageLoadOptions: Sendable {
    var maxPixel: Int
    var allowNetwork: Bool
    var fill: Bool = false
}

/// Boundary between Lumina and a source of photos. Production uses PhotoKit; the demo
/// configuration and tests use synthetic implementations.
protocol PhotoLibraryRepository: Sendable {
    func access() -> LibraryAccess
    func requestAccess() async -> LibraryAccess
    func fetchAssets() async throws -> [AssetInfo]
    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage
    /// SHA-256 of the primary original resource, streamed. nil when not locally available.
    func contentHash(for id: String, allowNetwork: Bool) async throws -> String?
    /// Size of original resources as reported by PhotoKit (OS 27+). Not the same as local disk use.
    func originalBytes(for ids: [String]) async -> [String: Int64]
    func delete(ids: [String]) async throws
    func setFavorite(_ value: Bool, id: String) async throws
    func createAlbum(title: String, ids: [String]) async throws
    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem>
    /// The video itself, for frame sampling, transcription and memory export.
    func videoAsset(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVAsset>
    /// Writes the original to a temporary file for sharing or drag-out.
    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL
    func changes() -> AsyncStream<Void>
    func startCaching(ids: [String], maxPixel: Int)
    func stopCaching(ids: [String], maxPixel: Int)
}

extension PhotoLibraryRepository {
    func videoAsset(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVAsset> {
        throw LuminaError.unsupported("This library has no videos.")
    }
}
