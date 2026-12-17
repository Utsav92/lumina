import Foundation
import CoreGraphics
import Accelerate
import Vision

struct QualityMetrics: Codable, Sendable, Hashable {
    var laplacianVariance: Double
    var meanLuma: Double
    var contrast: Double
    var clippedShadows: Double
    var clippedHighlights: Double
    var noiseSigma: Double
    var megapixels: Double
    /// Vision aesthetics mapped to 0...1; nil when the API can't run on this device.
    var aesthetics: Double?

    var sharpnessScore: Double { QualityScoring.sharpness(laplacianVariance) }
    var score: Double { QualityScoring.score(self) }
    var isBlurry: Bool { sharpnessScore < 0.25 }
    var explanations: [String] { QualityScoring.explanations(self) }
}

/// Scoring algorithm (documented in PERFORMANCE.md / FEATURES.md):
/// each metric is normalized to 0...1, then weighted 30/20/15/20/15
/// (sharpness, exposure, resolution, aesthetics, noise). If aesthetics is unavailable
/// its weight is redistributed proportionally over the other four.
enum QualityScoring {
    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    static func sharpness(_ variance: Double) -> Double { clamp((log10(max(variance, 1)) - 1) / 2.2) }
    static func exposure(_ m: QualityMetrics) -> Double {
        clamp(1 - abs(m.meanLuma - 0.5) * 1.6 - (m.clippedShadows + m.clippedHighlights) * 0.8)
    }
    static func resolution(_ mp: Double) -> Double { clamp(mp / 12) }
    static func noise(_ sigma: Double) -> Double { clamp(1 - sigma / 18) }

    static func score(_ m: QualityMetrics) -> Double {
        var parts: [(Double, Double)] = [(sharpness(m.laplacianVariance), 0.30), (exposure(m), 0.20),
                                         (resolution(m.megapixels), 0.15), (noise(m.noiseSigma), 0.15)]
        if let a = m.aesthetics { parts.append((clamp(a), 0.20)) }
        let weight = parts.reduce(0) { $0 + $1.1 }
        return (parts.reduce(0) { $0 + $1.0 * $1.1 } / weight * 100).rounded()
    }

    static func explanations(_ m: QualityMetrics) -> [String] {
        var out: [String] = []
        let s = sharpness(m.laplacianVariance)
        if s > 0.75 { out.append("Excellent sharpness") } else if s < 0.25 { out.append("Likely blurred") } else if s < 0.45 { out.append("Slightly soft, possibly motion blur") }
        if m.meanLuma < 0.22 || m.clippedShadows > 0.35 { out.append("Underexposed") }
        if m.meanLuma > 0.82 || m.clippedHighlights > 0.35 { out.append("Overexposed") }
        if m.contrast < 0.08 { out.append("Low contrast") }
        if m.megapixels < 2 { out.append("Low resolution") }
        if m.noiseSigma > 12 { out.append("Possibly excessive noise or fine texture") }
        return out.isEmpty ? ["No obvious technical issues"] : out
    }
}

enum QualityAnalyzer {
    /// 8-bit luma of the image drawn into a w×h buffer.
    static func gray(_ image: CGImage, width: Int, height: Int) throws -> [UInt8] {
        var px = [UInt8](repeating: 0, count: width * height)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let c = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { throw LuminaError.imageDecodeFailed }
        return px
    }

    static func measure(_ image: CGImage, originalPixels: Int) throws -> QualityMetrics {
        let scale = min(1, 512.0 / Double(max(image.width, image.height)))
        let w = max(8, Int(Double(image.width) * scale)), h = max(8, Int(Double(image.height) * scale))
        let luma = vDSP.integerToFloatingPoint(try gray(image, width: w, height: h), floatingPointType: Float.self)
        let n = Double(luma.count)
        let mean = Double(vDSP.mean(luma))
        let variance = max(0, Double(vDSP.meanSquare(luma)) - mean * mean)
        var shadows = 0, highlights = 0
        for v in luma { if v < 8 { shadows += 1 } else if v > 247 { highlights += 1 } }

        var lapSum = 0.0, lapSq = 0.0, noiseSum = 0.0
        luma.withUnsafeBufferPointer { p in
            for y in 1..<(h - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    let l = Double(p[i - 1] + p[i + 1] + p[i - w] + p[i + w] - 4 * p[i])
                    lapSum += l; lapSq += l * l
                    // Immerkaer's fast noise estimator kernel.
                    let k = p[i-w-1] - 2*p[i-w] + p[i-w+1] - 2*p[i-1] + 4*p[i] - 2*p[i+1] + p[i+w-1] - 2*p[i+w] + p[i+w+1]
                    noiseSum += Double(abs(k))
                }
            }
        }
        let inner = Double((w - 2) * (h - 2))
        let lapMean = lapSum / inner
        return QualityMetrics(laplacianVariance: lapSq / inner - lapMean * lapMean, meanLuma: mean / 255,
                              contrast: variance.squareRoot() / 255, clippedShadows: Double(shadows) / n,
                              clippedHighlights: Double(highlights) / n,
                              noiseSigma: noiseSum * (Double.pi / 2).squareRoot() / (6 * inner),
                              megapixels: Double(originalPixels) / 1_000_000, aesthetics: nil)
    }

    static func aesthetics(_ image: CGImage) async -> Double? {
        guard let obs = try? await CalculateImageAestheticsScoresRequest().perform(on: image) else { return nil }
        return (Double(obs.overallScore) + 1) / 2
    }
}
