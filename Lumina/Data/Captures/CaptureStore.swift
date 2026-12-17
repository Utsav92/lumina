import Foundation
import CoreGraphics
import ImageIO
import AVFoundation
import CryptoKit
import os

/// Photos and videos taken with Lumina's camera. They live only in the app's container and are
/// never written to the system photo library.
final class CaptureStore: Sendable {
    static let idPrefix = "lumina-capture:"
    static let videoExtensions = ["mov", "mp4"]
    static let imageExtensions = ["jpg", "png"]
    static func owns(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    private let directory: URL
    private let observers = OSAllocatedUnfairLock<[UUID: AsyncStream<Void>.Continuation]>(initialState: [:])

    init(directory: URL) { self.directory = directory }

    private func url(for id: String) throws -> URL {
        // Round-tripping through UUID keeps a crafted id from naming a path outside the folder.
        guard Self.owns(id), let uuid = UUID(uuidString: String(id.dropFirst(Self.idPrefix.count))) else { throw LuminaError.assetMissing }
        for ext in Self.videoExtensions + ["png"] {
            let video = directory.appending(path: "\(uuid.uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: video.path) { return video }
        }
        return directory.appending(path: "\(uuid.uuidString).jpg")
    }
    private func isVideo(_ file: URL) -> Bool { Self.videoExtensions.contains(file.pathExtension) }
    private func existing(_ id: String) throws -> URL {
        let u = try url(for: id)
        guard FileManager.default.fileExists(atPath: u.path) else { throw LuminaError.assetMissing }
        return u
    }
    private func favoriteMarker(_ file: URL) -> URL { file.deletingPathExtension().appendingPathExtension("favorite") }

    @discardableResult
    func add(jpeg: Data) throws -> String { try add(image: jpeg) }

    @discardableResult
    func add(image data: Data) throws -> String {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) > 0 else { throw LuminaError.imageDecodeFailed }
        let isPNG = (CGImageSourceGetType(src) as String?) == "public.png"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let uuid = UUID().uuidString
        let id = Self.idPrefix + uuid
        let file = directory.appending(path: "\(uuid).\(isPNG ? "png" : "jpg")")
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
        notify()
        return id
    }

    /// Moves a finished recording into the store.
    @discardableResult
    func add(videoAt source: URL) async throws -> String {
        let ext = source.pathExtension.lowercased()
        guard Self.videoExtensions.contains(ext),
              let tracks = try? await AVURLAsset(url: source).loadTracks(withMediaType: .video), !tracks.isEmpty
        else { throw LuminaError.unsupported("That recording couldn't be read as a video.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let uuid = UUID().uuidString
        let file = directory.appending(path: "\(uuid).\(ext)")
        try FileManager.default.moveItem(at: source, to: file)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
        #endif
        notify()
        return Self.idPrefix + uuid
    }

    private func videoAsset(_ file: URL, uuid: UUID, date: Date) async -> AssetInfo? {
        let av = AVURLAsset(url: file)
        guard let track = try? await av.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform),
              let duration = try? await av.load(.duration) else { return nil }
        let shown = size.applying(transform)
        return AssetInfo(id: Self.idPrefix + uuid.uuidString, creationDate: date, modificationDate: date,
                         width: Int(abs(shown.width).rounded()), height: Int(abs(shown.height).rounded()), mediaType: .video,
                         duration: duration.seconds, isFavorite: FileManager.default.fileExists(atPath: favoriteMarker(file).path))
    }

    func assets() async throws -> [AssetInfo] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let keys: [URLResourceKey] = [.creationDateKey]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        var videos: [AssetInfo] = []
        for file in files where isVideo(file) {
            guard let uuid = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
            let date = (try? file.resourceValues(forKeys: Set(keys)).creationDate) ?? .now
            if let a = await videoAsset(file, uuid: uuid, date: date) { videos.append(a) }
        }
        return videos + files.compactMap { file -> AssetInfo? in
                guard Self.imageExtensions.contains(file.pathExtension), let uuid = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                      let src = CGImageSourceCreateWithURL(file as CFURL, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                      var w = props[kCGImagePropertyPixelWidth] as? Int, var h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
                if let o = props[kCGImagePropertyOrientation] as? Int, o >= 5 { swap(&w, &h) }
                let date = (try? file.resourceValues(forKeys: Set(keys)).creationDate) ?? .now
                return AssetInfo(id: Self.idPrefix + uuid.uuidString, creationDate: date, modificationDate: date, width: w, height: h, mediaType: .photo,
                                 isFavorite: FileManager.default.fileExists(atPath: favoriteMarker(file).path))
            }
    }

    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        let file = try existing(id)
        if isVideo(file) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            generator.appliesPreferredTrackTransform = true
            let side = CGFloat(options.fill ? options.maxPixel * 2 : options.maxPixel)
            generator.maximumSize = CGSize(width: side, height: side)
            return try await generator.image(at: .zero).image
        }
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil) else { throw LuminaError.imageDecodeFailed }
        var side = options.maxPixel
        if options.fill, let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, min(w, h) > 0 {
            side = options.maxPixel * max(w, h) / min(w, h)
        }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { throw LuminaError.imageDecodeFailed }
        return img
    }

    func contentHash(for id: String) throws -> String {
        SHA256.hash(data: try Data(contentsOf: try existing(id), options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }
    func videoURL(for id: String) throws -> URL {
        let file = try existing(id)
        guard isVideo(file) else { throw LuminaError.unsupported("That item isn't a video.") }
        return file
    }
    func bytes(for id: String) -> Int64? {
        (try? existing(id)).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.map(Int64.init)
    }
    func delete(ids: [String]) throws {
        defer { notify() }
        for id in ids {
            let file = try existing(id)
            try FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: favoriteMarker(file))
        }
    }
    func setFavorite(_ value: Bool, id: String) throws {
        let marker = favoriteMarker(try existing(id))
        if value { try Data().write(to: marker) }
        else if FileManager.default.fileExists(atPath: marker.path) { try FileManager.default.removeItem(at: marker) }
        notify()
    }
    func exportFile(for id: String) throws -> URL {
        let file = try existing(id)
        let dir = URL.temporaryDirectory.appending(path: "LuminaShare/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = dir.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: file, to: out)
        return out
    }

    private func notify() { observers.withLock { o in for c in o.values { c.yield() } } }
    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { cont in
            let key = UUID()
            observers.withLock { $0[key] = cont }
            cont.onTermination = { [observers] _ in _ = observers.withLock { $0.removeValue(forKey: key) } }
        }
    }
}

/// Presents the system library and Lumina's own captures as one library.
struct CombinedPhotoRepository: PhotoLibraryRepository {
    let base: any PhotoLibraryRepository
    let captures: CaptureStore

    func access() -> LibraryAccess { base.access() }
    func requestAccess() async -> LibraryAccess { await base.requestAccess() }
    func fetchAssets() async throws -> [AssetInfo] {
        (try await base.fetchAssets() + (try await captures.assets())).sorted { $0.creationDate > $1.creationDate }
    }
    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        CaptureStore.owns(id) ? try await captures.image(for: id, options: options) : try await base.image(for: id, options: options)
    }
    func contentHash(for id: String, allowNetwork: Bool) async throws -> String? {
        CaptureStore.owns(id) ? try captures.contentHash(for: id) : try await base.contentHash(for: id, allowNetwork: allowNetwork)
    }
    func originalBytes(for ids: [String]) async -> [String: Int64] {
        var out = await base.originalBytes(for: ids.filter { !CaptureStore.owns($0) })
        for id in ids where CaptureStore.owns(id) { out[id] = captures.bytes(for: id) }
        return out
    }
    func delete(ids: [String]) async throws {
        let system = ids.filter { !CaptureStore.owns($0) }
        // System photos first: if the user cancels the system dialog, no capture is touched.
        if !system.isEmpty { try await base.delete(ids: system) }
        try captures.delete(ids: ids.filter(CaptureStore.owns))
    }
    func setFavorite(_ value: Bool, id: String) async throws {
        if CaptureStore.owns(id) { try captures.setFavorite(value, id: id) } else { try await base.setFavorite(value, id: id) }
    }
    func createAlbum(title: String, ids: [String]) async throws {
        guard !ids.contains(where: CaptureStore.owns) else {
            throw LuminaError.unsupported("Photos and videos taken in Lumina are private to Lumina, so they can't be added to an album in the Photos app.")
        }
        try await base.createAlbum(title: title, ids: ids)
    }
    func videoAsset(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVAsset> {
        if CaptureStore.owns(id) { return SendableBox(AVURLAsset(url: try captures.videoURL(for: id))) }
        return try await base.videoAsset(for: id, allowNetwork: allowNetwork)
    }
    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> {
        if CaptureStore.owns(id) { return SendableBox(AVPlayerItem(url: try captures.videoURL(for: id))) }
        return try await base.videoItem(for: id, allowNetwork: allowNetwork)
    }
    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL {
        CaptureStore.owns(id) ? try captures.exportFile(for: id) : try await base.exportFile(for: id, allowNetwork: allowNetwork)
    }
    func changes() -> AsyncStream<Void> {
        let a = base.changes(), b = captures.changes()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { cont in
            let t1 = Task { for await _ in a { cont.yield() } }
            let t2 = Task { for await _ in b { cont.yield() } }
            cont.onTermination = { _ in t1.cancel(); t2.cancel() }
        }
    }
    func startCaching(ids: [String], maxPixel: Int) { base.startCaching(ids: ids.filter { !CaptureStore.owns($0) }, maxPixel: maxPixel) }
    func stopCaching(ids: [String], maxPixel: Int) { base.stopCaching(ids: ids.filter { !CaptureStore.owns($0) }, maxPixel: maxPixel) }
}
