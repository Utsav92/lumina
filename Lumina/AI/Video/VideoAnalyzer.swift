import Foundation
import AVFoundation
import CoreGraphics
import Speech

/// Looks inside a video: frames sampled across its length, and optionally its speech.
/// Everything runs on the device.
enum VideoAnalyzer {
    static let maxFrames = 8

    static func sampleTimes(duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [0] }
        let n = min(maxFrames, max(2, Int((duration / 3).rounded(.up))))
        return (0..<n).map { duration * (Double($0) + 0.5) / Double(n) }
    }

    static func frames(of asset: AVAsset, maxPixel: Int = 1280) async throws -> [CGImage] {
        let duration = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        var out: [CGImage] = []
        for t in sampleTimes(duration: duration) {
            try Task.checkCancellation()
            if let f = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image { out.append(f) }
        }
        guard !out.isEmpty else { throw LuminaError.imageDecodeFailed }
        return out
    }

    /// Combines per-frame labels, keeping each label's best confidence.
    static func merge(_ perFrame: [[(label: String, confidence: Double)]]) -> [(label: String, confidence: Double)] {
        var best: [String: Double] = [:]
        for frame in perFrame { for o in frame { best[o.label] = max(best[o.label] ?? 0, o.confidence) } }
        return best.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    static func mergeText(_ texts: [String]) -> String {
        var seen = Set<String>(), lines: [String] = []
        for t in texts {
            for line in t.split(separator: "\n").map(String.init) where seen.insert(line.lowercased()).inserted { lines.append(line) }
        }
        return lines.joined(separator: "\n")
    }

    /// On-device transcript of the video's sound. Empty when it has no audio track.
    static func transcript(of asset: AVAsset) async throws -> String {
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { return "" }
        guard SpeechTranscriber.isAvailable else { throw LuminaError.unsupported("Speech transcription isn't available on this device.") }
        var found = await SpeechTranscriber.supportedLocale(equivalentTo: .current)
        if found == nil { found = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) }
        guard let locale = found else { throw LuminaError.unsupported("Speech transcription doesn't support this language.") }
        let audio = URL.temporaryDirectory.appending(path: "lumina-audio-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: audio) }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw LuminaError.exportFailed("audio extraction unavailable") }
        try await session.export(to: audio, as: .m4a)
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let text = transcriber.results.reduce(into: "") { acc, r in
            if r.isFinal { acc += String(r.text.characters) }
        }
        do {
            let file = try AVAudioFile(forReading: audio)
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else { await analyzer.cancelAndFinishNow() }
        } catch {
            await analyzer.cancelAndFinishNow()
            _ = try? await text
            throw error
        }
        return try await text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
