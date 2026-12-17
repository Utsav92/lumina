import SwiftUI
import CoreGraphics

/// In-memory thumbnail cache in front of a PhotoLibraryRepository.
final class PhotoLibraryService: @unchecked Sendable {
    // NSCache is thread-safe.
    private let cache = NSCache<NSString, CGImage>()
    let repository: any PhotoLibraryRepository

    init(repository: any PhotoLibraryRepository) {
        self.repository = repository
        cache.totalCostLimit = 160 * 1024 * 1024
    }

    func thumbnail(for id: String, maxPixel: Int, fill: Bool = true) async throws -> CGImage {
        let key = "\(id)|\(maxPixel)|\(fill)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img: CGImage
        do { img = try await repository.image(for: id, options: .init(maxPixel: maxPixel, allowNetwork: false, fill: fill)) }
        catch LuminaError.iCloudOnly { img = try await repository.image(for: id, options: .init(maxPixel: maxPixel, allowNetwork: true, fill: fill)) }
        cache.setObject(img, forKey: key, cost: img.bytesPerRow * img.height)
        return img
    }

    func clear() { cache.removeAllObjects() }
}
