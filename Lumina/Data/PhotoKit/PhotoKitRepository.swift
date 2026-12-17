import Foundation
import Photos
import AVFoundation
import CryptoKit
import CoreGraphics
import os
#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class PhotoKitRepository: NSObject, PhotoLibraryRepository, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    // PHCachingImageManager is documented as thread-safe; observers are guarded by a lock.
    private let manager = PHCachingImageManager()
    private let observers = OSAllocatedUnfairLock<[UUID: AsyncStream<Void>.Continuation]>(initialState: [:])
    private let registered = OSAllocatedUnfairLock(initialState: false)

    private static func map(_ s: PHAuthorizationStatus) -> LibraryAccess {
        switch s {
        case .authorized: .full
        case .limited: .limited
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    func access() -> LibraryAccess { Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }
    func requestAccess() async -> LibraryAccess { Self.map(await PHPhotoLibrary.requestAuthorization(for: .readWrite)) }

    func fetchAssets() async throws -> [AssetInfo] {
        guard access().canRead else { throw LuminaError.permissionDenied }
        if registered.withLock({ done in defer { done = true }; return !done }) {
            PHPhotoLibrary.shared().register(self)
        }
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.includeHiddenAssets = false
        opts.includeAllBurstAssets = true
        opts.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: opts)
        var raw = Set<String>()
        // RAW identification: RAW-only assets are members of the system RAW smart album.
        let rawAlbums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumRAW, options: nil)
        rawAlbums.enumerateObjects { album, _, _ in
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { a, _, _ in raw.insert(a.localIdentifier) }
        }
        var out: [AssetInfo] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { a, _, _ in
            let type: MediaType = a.mediaType == .video ? .video : a.mediaSubtypes.contains(.photoLive) ? .livePhoto : .photo
            out.append(AssetInfo(
                id: a.localIdentifier, creationDate: a.creationDate ?? .distantPast,
                modificationDate: a.modificationDate ?? a.creationDate ?? .distantPast,
                width: a.pixelWidth, height: a.pixelHeight, mediaType: type, duration: a.duration,
                latitude: a.location?.coordinate.latitude, longitude: a.location?.coordinate.longitude,
                isFavorite: a.isFavorite, isScreenshot: a.mediaSubtypes.contains(.photoScreenshot),
                isScreenRecording: a.mediaSubtypes.contains(.videoScreenRecording),
                isRAW: raw.contains(a.localIdentifier), burstID: a.burstIdentifier, isHidden: a.isHidden))
        }
        return out
    }

    func asset(_ id: String) throws -> PHAsset {
        let opts = PHFetchOptions()
        opts.includeAllBurstAssets = true
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: opts).firstObject else { throw LuminaError.assetMissing }
        return a
    }

    private func requestOptions(network: Bool) -> PHImageRequestOptions {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = network
        o.deliveryMode = .highQualityFormat
        o.resizeMode = .fast
        return o
    }

    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        let a = try asset(id)
        let state = OSAllocatedUnfairLock<(id: PHImageRequestID?, cancelled: Bool)>(initialState: (nil, false))
        let manager = self.manager
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let size = CGSize(width: options.maxPixel, height: options.maxPixel)
                let req = manager.requestImage(for: a, targetSize: size, contentMode: options.fill ? .aspectFill : .aspectFit,
                                               options: requestOptions(network: options.allowNetwork)) { image, info in
                    // highQualityFormat delivers exactly once, including on cancel and failure.
                    if let image {
                        #if os(macOS)
                        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                        #else
                        let cg = Self.uprightCGImage(image)
                        #endif
                        if let cg { cont.resume(returning: cg) } else { cont.resume(throwing: LuminaError.imageDecodeFailed) }
                    } else if (info?[PHImageCancelledKey] as? Bool) == true {
                        cont.resume(throwing: CancellationError())
                    } else if (info?[PHImageResultIsInCloudKey] as? Bool) == true {
                        cont.resume(throwing: LuminaError.iCloudOnly)
                    } else {
                        cont.resume(throwing: LuminaError.imageDecodeFailed)
                    }
                }
                let cancelNow = state.withLock { s in s.id = req; return s.cancelled }
                if cancelNow { manager.cancelImageRequest(req) }
            }
        } onCancel: {
            let req = state.withLock { s in s.cancelled = true; return s.id }
            if let req { manager.cancelImageRequest(req) }
        }
    }

    #if !os(macOS)
    private static func uprightCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up { return image.cgImage }
        let f = UIGraphicsImageRendererFormat(); f.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: f).image { _ in image.draw(at: .zero) }.cgImage
    }
    #endif

    private func primaryResource(_ a: PHAsset) -> PHAssetResource? {
        let all = PHAssetResource.assetResources(for: a)
        let wanted: PHAssetResourceType = a.mediaType == .video ? .video : .photo
        return all.first { $0.type == wanted } ?? all.first
    }

    func contentHash(for id: String, allowNetwork: Bool) async throws -> String? {
        guard let res = primaryResource(try asset(id)) else { return nil }
        let hasher = OSAllocatedUnfairLock(initialState: SHA256())
        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = allowNetwork
        return await withCheckedContinuation { cont in
            PHAssetResourceManager.default().requestData(for: res, options: opts) { chunk in
                hasher.withLock { $0.update(data: chunk) }
            } completionHandler: { error in
                if error != nil { cont.resume(returning: nil); return }
                let digest = hasher.withLock { $0.finalize() }
                cont.resume(returning: digest.map { String(format: "%02x", $0) }.joined())
            }
        }
    }

    func originalBytes(for ids: [String]) async -> [String: Int64] {
        guard #available(iOS 27, macOS 27, *) else { return [:] }
        var out: [String: Int64] = [:]
        let opts = PHFetchOptions(); opts.includeAllBurstAssets = true
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: opts).enumerateObjects { a, _, _ in
            let sizes = PHAssetResource.assetResources(for: a).compactMap(\.dataSize)
            if !sizes.isEmpty { out[a.localIdentifier] = Int64(sizes.reduce(0, +)) }
        }
        return out
    }

    func delete(ids: [String]) async throws {
        let opts = PHFetchOptions(); opts.includeAllBurstAssets = true
        let assets = SendableBox(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: opts))
        guard assets.value.count > 0 else { throw LuminaError.assetMissing }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets.value) }
        } catch let e as PHPhotosError where e.code == .userCancelled {
            throw LuminaError.deletionCancelled
        }
    }

    func setFavorite(_ value: Bool, id: String) async throws {
        let a = SendableBox(try asset(id))
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: a.value).isFavorite = value }
    }

    func createAlbum(title: String, ids: [String]) async throws {
        let assets = SendableBox(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil))
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title).addAssets(assets.value)
        }
    }

    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> {
        let a = try asset(id)
        let opts = PHVideoRequestOptions(); opts.isNetworkAccessAllowed = allowNetwork
        return try await withCheckedThrowingContinuation { cont in
            manager.requestPlayerItem(forVideo: a, options: opts) { item, _ in
                if let item { cont.resume(returning: SendableBox(item)) } else { cont.resume(throwing: LuminaError.iCloudOnly) }
            }
        }
    }

    func videoAsset(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVAsset> {
        let a = try asset(id)
        let opts = PHVideoRequestOptions(); opts.isNetworkAccessAllowed = allowNetwork
        opts.deliveryMode = .highQualityFormat
        return try await withCheckedThrowingContinuation { cont in
            manager.requestAVAsset(forVideo: a, options: opts) { av, _, _ in
                if let av { cont.resume(returning: SendableBox(av)) } else { cont.resume(throwing: LuminaError.iCloudOnly) }
            }
        }
    }

    func livePhoto(for id: String) async -> SendableBox<PHLivePhoto>? {
        guard let a = try? asset(id) else { return nil }
        let opts = PHLivePhotoRequestOptions(); opts.deliveryMode = .highQualityFormat; opts.isNetworkAccessAllowed = true
        return await withCheckedContinuation { cont in
            manager.requestLivePhoto(for: a, targetSize: PHImageManagerMaximumSize, contentMode: .aspectFit, options: opts) { lp, _ in
                cont.resume(returning: lp.map(SendableBox.init))
            }
        }
    }

    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL {
        let a = try asset(id)
        guard let res = primaryResource(a) else { throw LuminaError.assetMissing }
        let name: String
        if #available(iOS 27, macOS 27, *) { name = res.filename ?? "photo" } else { name = res.originalFilename }
        let dir = URL.temporaryDirectory.appending(path: "LuminaShare/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: (name as NSString).lastPathComponent)
        let opts = PHAssetResourceRequestOptions(); opts.isNetworkAccessAllowed = allowNetwork
        try await PHAssetResourceManager.default().writeData(for: res, toFile: url, options: opts)
        return url
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { cont in
            let key = UUID()
            observers.withLock { $0[key] = cont }
            cont.onTermination = { [observers] _ in _ = observers.withLock { $0.removeValue(forKey: key) } }
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        observers.withLock { obs in for c in obs.values { c.yield() } }
    }

    func startCaching(ids: [String], maxPixel: Int) {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        let assets = r.objects(at: IndexSet(0..<r.count))
        manager.startCachingImages(for: assets, targetSize: CGSize(width: maxPixel, height: maxPixel), contentMode: .aspectFill, options: requestOptions(network: false))
    }
    func stopCaching(ids: [String], maxPixel: Int) {
        let r = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        let assets = r.objects(at: IndexSet(0..<r.count))
        manager.stopCachingImages(for: assets, targetSize: CGSize(width: maxPixel, height: maxPixel), contentMode: .aspectFill, options: requestOptions(network: false))
    }
}
