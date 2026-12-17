import Foundation

struct AnalysisStages: OptionSet, Codable, Sendable, Hashable {
    let rawValue: Int
    static let classification = AnalysisStages(rawValue: 1 << 0)
    static let visualHash = AnalysisStages(rawValue: 1 << 1)
    static let quality = AnalysisStages(rawValue: 1 << 2)
    static let ocr = AnalysisStages(rawValue: 1 << 3)
    static let faces = AnalysisStages(rawValue: 1 << 4)
    static let embedding = AnalysisStages(rawValue: 1 << 5)
    static let featurePrint = AnalysisStages(rawValue: 1 << 6)
    /// Frames sampled across a video: labels, on-screen text, embeddings.
    static let videoContent = AnalysisStages(rawValue: 1 << 7)
    static let speech = AnalysisStages(rawValue: 1 << 8)
}

/// Read model joining a PhotoKit asset with everything Lumina has learned about it.
struct IndexedPhoto: Identifiable, Sendable, Hashable {
    var asset: AssetInfo
    var tags: [TagInfo] = []
    var qualityScore: Double?
    var quality: QualityMetrics?
    var perceptualHash: UInt64?
    var differenceHash: UInt64?
    var contentHash: String?
    var measuredBytes: Int64?
    var ocrText: String?
    var ocrLanguage: String?
    var stages: AnalysisStages = []
    var personGroupIDs: Set<UUID> = []
    var locationName: String?
    var recommendationDismissed = false

    var id: String { asset.id }
    var bytes: Int64 { measuredBytes ?? asset.estimatedBytes }

    func categories(threshold: Double) -> Set<PhotoCategory> {
        var out = Set<PhotoCategory>()
        var rejected = Set<PhotoCategory>()
        for t in tags {
            guard let c = t.category else { continue }
            if t.isRejected { rejected.insert(c) }
            else if t.isUserAssigned || t.confidence >= threshold { out.insert(c) }
        }
        if asset.isScreenshot { out.insert(.screenshots) }
        return out.subtracting(rejected)
    }
}
