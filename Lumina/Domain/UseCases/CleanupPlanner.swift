import Foundation

enum CleanupCategory: String, CaseIterable, Identifiable, Sendable {
    // Declaration order is attribution priority: an asset is counted in the first category it matches.
    case exact, similar, blurry, screenRecordings, screenshots, largeVideos, lowResolution, bursts
    var id: String { rawValue }
    var title: String {
        switch self {
        case .exact: "Exact duplicates"
        case .similar: "Similar photos"
        case .blurry: "Blurry photos"
        case .screenRecordings: "Old screen recordings"
        case .screenshots: "Screenshots"
        case .largeVideos: "Large videos"
        case .lowResolution: "Low-resolution images"
        case .bursts: "Burst photos"
        }
    }
    var symbol: String {
        switch self {
        case .exact: "square.on.square"
        case .similar: "square.stack.3d.up"
        case .blurry: "drop.halffull"
        case .screenRecordings: "record.circle"
        case .screenshots: "camera.viewfinder"
        case .largeVideos: "film"
        case .lowResolution: "arrow.down.right.and.arrow.up.left"
        case .bursts: "rectangle.stack"
        }
    }
}

struct CleanupPlan: Sendable {
    /// Full candidate list per category (may overlap).
    var candidates: [CleanupCategory: [String]] = [:]
    /// Bytes attributed to each category, with every asset counted once across all categories.
    var attributedBytes: [CleanupCategory: Int64] = [:]
    var totalReclaimable: Int64 { attributedBytes.values.reduce(0, +) }
}

enum CleanupPlanner {
    static let largeVideoBytes: Int64 = 200_000_000

    static func plan(photos: [IndexedPhoto], duplicates: [DuplicateSet], now: Date = .now) -> CleanupPlan {
        var plan = CleanupPlan()
        for set in duplicates {
            let extras = set.members.map(\.id).filter { $0 != set.recommendedID }
            let cat: CleanupCategory = set.kind == .exact ? .exact : set.kind == .similar ? .similar : .bursts
            plan.candidates[cat, default: []].append(contentsOf: extras)
        }
        for p in photos {
            let a = p.asset
            if a.mediaType != .video, p.quality?.isBlurry == true, !p.recommendationDismissed, !a.isScreenshot { plan.candidates[.blurry, default: []].append(p.id) }
            if a.isScreenRecording, a.creationDate < now.addingTimeInterval(-30 * 86_400) { plan.candidates[.screenRecordings, default: []].append(p.id) }
            if a.isScreenshot { plan.candidates[.screenshots, default: []].append(p.id) }
            if a.mediaType == .video, p.bytes >= largeVideoBytes { plan.candidates[.largeVideos, default: []].append(p.id) }
            if a.mediaType == .photo, !a.isScreenshot, a.pixelCount > 0, a.pixelCount < 1_000_000 { plan.candidates[.lowResolution, default: []].append(p.id) }
        }
        let bytes = Dictionary(photos.map { ($0.id, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        var counted = Set<String>()
        for c in CleanupCategory.allCases {
            var seen = Set<String>()
            plan.candidates[c] = plan.candidates[c]?.filter { seen.insert($0).inserted }
            var total: Int64 = 0
            for id in plan.candidates[c] ?? [] where counted.insert(id).inserted { total += bytes[id] ?? 0 }
            plan.attributedBytes[c] = total
        }
        return plan
    }
}
