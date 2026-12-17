import Foundation
import CoreGraphics
import CoreText
import CoreImage
import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import os

/// Procedurally drawn photo library for the simulator, UI tests and unit tests.
/// Only used when launched with -LuminaDemo (or under test). Contains deliberate exact
/// duplicates, a blurred frame, a burst, screenshots with text, and geotagged items.
final class DemoPhotoRepository: PhotoLibraryRepository, @unchecked Sendable {
    private struct Spec: Sendable { var seed: Int; var text: [String]; var blur: Bool; var variant: Int }
    private let state: OSAllocatedUnfairLock<([AssetInfo], [String: Spec])>
    private let continuations = OSAllocatedUnfairLock<[UUID: AsyncStream<Void>.Continuation]>(initialState: [:])

    init(now: Date = .now) {
        var assets: [AssetInfo] = []
        var specs: [String: Spec] = [:]
        func add(_ id: String, days: Double, seed: Int, w: Int = 1200, h: Int = 900, text: [String] = [], blur: Bool = false,
                 variant: Int = 0, lat: Double? = nil, lon: Double? = nil, fav: Bool = false, shot: Bool = false, burst: String? = nil, seconds: Double = 0) {
            let d = now.addingTimeInterval(-days * 86_400 + seconds)
            assets.append(AssetInfo(id: id, creationDate: d, modificationDate: d, width: w, height: h, mediaType: .photo,
                                    latitude: lat, longitude: lon, isFavorite: fav, isScreenshot: shot, burstID: burst))
            specs[id] = Spec(seed: seed, text: text, blur: blur, variant: variant)
        }
        for i in 0..<24 {
            let paris = i < 6, sf = i >= 6 && i < 12
            add("demo-scene-\(i)", days: paris ? 40 + Double(i) * 0.05 : sf ? 120 + Double(i) * 0.05 : Double(i) * 9 + 2, seed: 10 + i,
                lat: paris ? 48.8566 + Double(i) * 0.001 : sf ? 37.7749 + Double(i) * 0.001 : nil,
                lon: paris ? 2.3522 : sf ? -122.4194 : nil, fav: i % 5 == 0)
        }
        add("demo-dup-a", days: 15, seed: 500)
        add("demo-dup-b", days: 14, seed: 500)
        add("demo-blurry", days: 8, seed: 600, blur: true)
        for i in 0..<3 { add("demo-burst-\(i)", days: 5, seed: 700, variant: i + 1, burst: "demo-burst", seconds: Double(i)) }
        add("demo-receipt", days: 20, seed: 800, w: 900, h: 1200, text: ["CORNER MARKET", "Receipt", "Coffee beans   12.50", "Oranges   4.20", "TOTAL   16.70"], shot: false)
        add("demo-screenshot", days: 3, seed: 801, w: 900, h: 1200, text: ["Team offsite agenda", "Friday 10:00 planning", "hello@example.com", "https://example.com"], shot: true)
        state = OSAllocatedUnfairLock(initialState: (assets.sorted { $0.creationDate > $1.creationDate }, specs))
    }

    func access() -> LibraryAccess { .full }
    func requestAccess() async -> LibraryAccess { .full }
    func fetchAssets() async throws -> [AssetInfo] { state.withLock { $0.0 } }

    func image(for id: String, options: ImageLoadOptions) async throws -> CGImage {
        guard let (asset, spec) = state.withLock({ s in s.1[id].flatMap { spec in s.0.first { $0.id == id }.map { ($0, spec) } } }) else { throw LuminaError.assetMissing }
        let scale = min(1, Double(options.maxPixel) / Double(max(asset.width, asset.height)))
        let w = Int(Double(asset.width) * scale), h = Int(Double(asset.height) * scale)
        return try Self.draw(width: w, height: h, seed: spec.seed, variant: spec.variant, text: spec.text, blur: spec.blur)
    }

    static func draw(width w: Int, height h: Int, seed: Int, variant: Int = 0, text: [String] = [], blur: Bool = false) throws -> CGImage {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw LuminaError.imageDecodeFailed }
        var rng = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407
        func rand() -> CGFloat { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(rng >> 40) / CGFloat(1 << 24) }
        let W = CGFloat(w), H = CGFloat(h)
        if text.isEmpty {
            let colors = (0..<2).map { _ in CGColor(srgbRed: rand(), green: rand(), blue: rand() * 0.6 + 0.4, alpha: 1) }
            if let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: W * rand(), y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            for _ in 0..<28 {
                c.setFillColor(CGColor(srgbRed: rand(), green: rand(), blue: rand(), alpha: 0.75))
                let s = (0.06 + rand() * 0.3) * W
                let r = CGRect(x: rand() * W - s / 2, y: rand() * H - s / 2, width: s, height: s)
                if rand() > 0.5 { c.fillEllipse(in: r) } else { c.fill(r) }
            }
            if variant > 0 {
                c.setFillColor(CGColor(gray: 1, alpha: 0.9))
                c.fillEllipse(in: CGRect(x: W * (0.45 + CGFloat(variant) * 0.012), y: H * 0.5, width: W * 0.025, height: W * 0.025))
            }
        } else {
            c.setFillColor(CGColor(gray: 0.98, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            for (i, line) in text.enumerated() {
                let font = CTFontCreateWithName("Helvetica" as CFString, W / 17, nil)
                let s = NSAttributedString(string: line, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.05, alpha: 1)])
                c.textPosition = CGPoint(x: W * 0.07, y: H * 0.86 - CGFloat(i) * W / 8)
                CTLineDraw(CTLineCreateWithAttributedString(s), c)
            }
        }
        guard let img = c.makeImage() else { throw LuminaError.imageDecodeFailed }
        guard blur else { return img }
        let ci = CIImage(cgImage: img)
        let out = ci.clampedToExtent().applyingGaussianBlur(sigma: Double(w) / 45).cropped(to: ci.extent)
        guard let b = CIContext().createCGImage(out, from: ci.extent) else { throw LuminaError.imageDecodeFailed }
        return b
    }

    func contentHash(for id: String, allowNetwork: Bool) async throws -> String? {
        guard let spec = state.withLock({ $0.1[id] }) else { throw LuminaError.assetMissing }
        let key = "\(spec.seed)|\(spec.variant)|\(spec.blur)|\(spec.text.joined())"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func originalBytes(for ids: [String]) async -> [String: Int64] { [:] }

    func delete(ids: [String]) async throws {
        let set = Set(ids)
        state.withLock { s in s.0.removeAll { set.contains($0.id) }; for id in ids { s.1[id] = nil } }
        notify()
    }
    func setFavorite(_ value: Bool, id: String) async throws {
        state.withLock { s in if let i = s.0.firstIndex(where: { $0.id == id }) { s.0[i].isFavorite = value } }
        notify()
    }
    func createAlbum(title: String, ids: [String]) async throws {}
    func videoItem(for id: String, allowNetwork: Bool) async throws -> SendableBox<AVPlayerItem> { throw LuminaError.unsupported("The demo library has no videos.") }
    func exportFile(for id: String, allowNetwork: Bool) async throws -> URL {
        let img = try await image(for: id, options: .init(maxPixel: 1200, allowNetwork: false))
        let url = URL.temporaryDirectory.appending(path: "\(id).png")
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw LuminaError.exportFailed("image destination") }
        CGImageDestinationAddImage(d, img, nil)
        guard CGImageDestinationFinalize(d) else { throw LuminaError.exportFailed("PNG encoding") }
        return url
    }
    private func notify() { continuations.withLock { c in for x in c.values { x.yield() } } }
    func changes() -> AsyncStream<Void> {
        AsyncStream { cont in
            let key = UUID()
            continuations.withLock { $0[key] = cont }
            cont.onTermination = { [continuations] _ in _ = continuations.withLock { $0.removeValue(forKey: key) } }
        }
    }
    func startCaching(ids: [String], maxPixel: Int) {}
    func stopCaching(ids: [String], maxPixel: Int) {}
}
