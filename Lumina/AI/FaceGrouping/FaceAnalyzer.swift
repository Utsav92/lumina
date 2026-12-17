import Foundation
import Vision
import CoreImage
import CoreGraphics

enum FaceAnalyzer {
    struct Detected: Sendable { var box: [Double]; var confidence: Double; var crop: CGImage }

    /// Detects faces with landmarks and returns crops rotated so the eyes are level.
    static func detect(in image: CGImage) async throws -> [Detected] {
        let faces = try await DetectFaceLandmarksRequest().perform(on: image)
        guard !faces.isEmpty else { return [] }
        let W = CGFloat(image.width), H = CGFloat(image.height)
        let ci = CIImage(cgImage: image)
        let ctx = CIContext()
        var out: [Detected] = []
        for f in faces {
            let r = f.boundingBox.cgRect
            let px = CGRect(x: r.minX * W, y: r.minY * H, width: r.width * W, height: r.height * H)
            guard px.width >= 48 else { continue }
            var angle: CGFloat = 0
            if let lm = f.landmarks {
                func center(_ pts: [CGPoint]) -> CGPoint? {
                    guard !pts.isEmpty else { return nil }
                    return CGPoint(x: pts.map(\.x).reduce(0, +) / CGFloat(pts.count), y: pts.map(\.y).reduce(0, +) / CGFloat(pts.count))
                }
                let size = CGSize(width: W, height: H)
                if let a = center(lm.leftEye.pointsInImageCoordinates(size)), let b = center(lm.rightEye.pointsInImageCoordinates(size)) {
                    let (l, rr) = a.x < b.x ? (a, b) : (b, a)
                    angle = atan2(rr.y - l.y, rr.x - l.x)
                }
            }
            let side = max(px.width, px.height) * 1.2
            let mid = CGPoint(x: px.midX, y: px.midY)
            let t = CGAffineTransform(translationX: mid.x, y: mid.y).rotated(by: -angle).translatedBy(x: -mid.x, y: -mid.y)
            let rect = CGRect(x: mid.x - side / 2, y: mid.y - side / 2, width: side, height: side)
            guard let crop = ctx.createCGImage(ci.clampedToExtent().transformed(by: t), from: rect) else { continue }
            out.append(Detected(box: [r.minX, r.minY, r.width, r.height].map(Double.init), confidence: Double(f.confidence), crop: crop))
        }
        return out
    }

    /// Best face capture quality in the image (0...1), where Vision supports it.
    static func captureQuality(in image: CGImage) async -> Double? {
        guard let faces = try? await DetectFaceCaptureQualityRequest().perform(on: image) else { return nil }
        return faces.compactMap { $0.captureQuality.map { Double($0.score) } }.max()
    }
}
