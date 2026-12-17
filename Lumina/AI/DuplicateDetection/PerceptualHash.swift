import Foundation
import CoreGraphics

enum PerceptualHash {
    static func distance(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    static func dHash(_ image: CGImage) throws -> UInt64 {
        let px = try QualityAnalyzer.gray(image, width: 9, height: 8)
        var h: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 where px[y * 9 + x] > px[y * 9 + x + 1] { h |= 1 << UInt64(y * 8 + x) } }
        return h
    }

    private static let cosTable: [Double] = {
        var t = [Double](repeating: 0, count: 8 * 32)
        for u in 0..<8 { for x in 0..<32 { t[u * 32 + x] = cos((2 * Double(x) + 1) * Double(u) * .pi / 64) } }
        return t
    }()

    /// Classic DCT pHash: 32×32 luma, top-left 8×8 coefficients, thresholded at their median.
    static func pHash(_ image: CGImage) throws -> UInt64 {
        let px = try QualityAnalyzer.gray(image, width: 32, height: 32)
        var rows = [Double](repeating: 0, count: 32 * 8)
        for y in 0..<32 { for u in 0..<8 {
            var s = 0.0
            for x in 0..<32 { s += Double(px[y * 32 + x]) * cosTable[u * 32 + x] }
            rows[y * 8 + u] = s
        }}
        var coeff = [Double](repeating: 0, count: 64)
        for v in 0..<8 { for u in 0..<8 {
            var s = 0.0
            for y in 0..<32 { s += rows[y * 8 + u] * cosTable[v * 32 + y] }
            coeff[v * 8 + u] = s
        }}
        let median = coeff.dropFirst().sorted()[31]
        var h: UInt64 = 0
        for i in 1..<64 where coeff[i] > median { h |= 1 << UInt64(i) }
        return h
    }
}
