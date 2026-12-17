import Foundation
import AVFoundation
import CoreGraphics

/// Renders a memory as an H.264 slideshow with crossfades and, optionally, a user-provided soundtrack.
enum ExportService {
    static let maxClipSeconds: Double = 5

    static func renderMemory(ids: [String], repository: any PhotoLibraryRepository, music: URL?, allowNetwork: Bool,
                             size: CGSize = CGSize(width: 1080, height: 1920), secondsPerPhoto: Double = 2.8,
                             progress: @escaping @Sendable (Double) async -> Void) async throws -> URL {
        let out = URL.temporaryDirectory.appending(path: "Lumina-Memory-\(UUID().uuidString.prefix(8)).mp4")
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        guard writer.canAdd(input) else { throw LuminaError.exportFailed("video encoder unavailable") }
        writer.add(input)
        guard writer.startWriting() else { throw LuminaError.exportFailed(writer.error?.localizedDescription ?? "couldn't start") }
        writer.startSession(atSourceTime: .zero)

        let fps = 30, hold = Int(secondsPerPhoto * 30), fade = 15
        var previous: CGImage?
        var frame = 0, rendered = 0
        func append(_ image: CGImage, previous: CGImage?, alpha: Double, zoom: Double) async throws {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard let pool = adaptor.pixelBufferPool else { throw LuminaError.exportFailed("no pixel buffer pool") }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buffer = pb else { throw LuminaError.exportFailed("out of memory") }
            draw(into: buffer, size: size, current: image, previous: alpha < 1 ? previous : nil, alpha: alpha, zoom: zoom)
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))) else { throw LuminaError.exportFailed(writer.error?.localizedDescription ?? "append failed") }
            frame += 1
        }
        do {
            for (n, id) in ids.enumerated() {
                try Task.checkCancellation()
                var image: CGImage
                if let av = try? await repository.videoAsset(for: id, allowNetwork: allowNetwork).value,
                   let length = try? await av.load(.duration).seconds, length > 0 {
                    // A video contributes its first few seconds as moving footage.
                    let generator = AVAssetImageGenerator(asset: av)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = size
                    let count = max(1, Int(min(length, maxClipSeconds) * Double(fps)))
                    var last: CGImage?
                    for i in 0..<count {
                        try Task.checkCancellation()
                        if let f = try? await generator.image(at: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps))).image { last = f }
                        guard let shown = last else { continue }
                        try await append(shown, previous: previous, alpha: previous == nil ? 1 : min(1, Double(i + 1) / Double(fade)), zoom: 1)
                    }
                    guard let end = last else { continue }
                    image = end
                } else {
                    guard let still = try? await repository.image(for: id, options: .init(maxPixel: Int(max(size.width, size.height)), allowNetwork: allowNetwork)) else { continue }
                    image = still
                    for i in 0..<hold {
                        try await append(image, previous: previous, alpha: previous == nil ? 1 : min(1, Double(i + 1) / Double(fade)), zoom: 1 + 0.06 * Double(i) / Double(hold))
                    }
                }
                rendered += 1
                previous = image
                await progress(Double(n + 1) / Double(ids.count))
            }
            guard rendered > 0 else { throw LuminaError.exportFailed("none of the photos could be loaded") }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw LuminaError.exportFailed(writer.error?.localizedDescription ?? "writer failed") }
        guard let music else { return out }
        return try await addMusic(to: out, music: music)
    }

    private static func draw(into buffer: CVPixelBuffer, size: CGSize, current: CGImage, previous: CGImage?, alpha: Double, zoom: Double) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
        func fit(_ img: CGImage, _ z: Double) -> CGRect {
            let s = min(size.width / Double(img.width), size.height / Double(img.height)) * z
            let w = Double(img.width) * s, h = Double(img.height) * s
            return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        }
        if let p = previous { c.setAlpha(1 - alpha); c.draw(p, in: fit(p, 1.06)) }
        c.setAlpha(alpha); c.draw(current, in: fit(current, zoom))
    }

    private static func addMusic(to video: URL, music: URL) async throws -> URL {
        let scoped = music.startAccessingSecurityScopedResource()
        defer { if scoped { music.stopAccessingSecurityScopedResource() } }
        let comp = AVMutableComposition()
        let v = AVURLAsset(url: video), a = AVURLAsset(url: music)
        let duration = try await v.load(.duration)
        guard let vt = try await v.loadTracks(withMediaType: .video).first,
              let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw LuminaError.exportFailed("missing video track") }
        try cv.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: vt, at: .zero)
        guard let at = try await a.loadTracks(withMediaType: .audio).first,
              let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw LuminaError.exportFailed("that file has no audio track") }
        let audioLength = min(try await a.load(.duration), duration)
        try ca.insertTimeRange(CMTimeRange(start: .zero, duration: audioLength), of: at, at: .zero)
        guard let session = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { throw LuminaError.exportFailed("export session unavailable") }
        let out = URL.temporaryDirectory.appending(path: "Lumina-Memory-\(UUID().uuidString.prefix(8)).mp4")
        try await session.export(to: out, as: .mp4)
        try? FileManager.default.removeItem(at: video)
        return out
    }
}
