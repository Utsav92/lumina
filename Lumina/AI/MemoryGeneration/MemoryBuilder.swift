import Foundation
import CoreLocation
import FoundationModels

struct MemoryInfo: Identifiable, Sendable, Hashable {
    var id = UUID()
    var title: String
    var summary: String
    var assetIDs: [String]
    var start: Date
    var end: Date
    var locationName: String?
}

enum MemoryBuilder {
    /// Splits photos into events wherever there's a long time gap or a large jump in location.
    static func events(_ photos: [IndexedPhoto], maxGap: TimeInterval = 36 * 3600, maxDistance: Double = 80_000) -> [[IndexedPhoto]] {
        let sorted = photos.filter { $0.asset.mediaType != .video && !$0.asset.isScreenshot }.sorted { $0.asset.creationDate < $1.asset.creationDate }
        var out: [[IndexedPhoto]] = []
        for p in sorted {
            if let last = out.last?.last, p.asset.creationDate.timeIntervalSince(last.asset.creationDate) <= maxGap, DuplicateEngine.near(p.asset, last.asset, maxDistance) {
                out[out.count - 1].append(p)
            } else { out.append([p]) }
        }
        return out
    }

    static func bestPhotos(_ photos: [IndexedPhoto], limit: Int = 30) -> [IndexedPhoto] {
        var kept: [IndexedPhoto] = []
        for p in photos.sorted(by: { ($0.qualityScore ?? 0) > ($1.qualityScore ?? 0) }) where kept.count < limit {
            if let h = p.perceptualHash, kept.contains(where: { k in k.perceptualHash.map { PerceptualHash.distance($0, h) <= 10 } ?? false }) { continue }
            kept.append(p)
        }
        return kept.sorted { $0.asset.creationDate < $1.asset.creationDate }
    }

    static func template(_ photos: [IndexedPhoto], calendar: Calendar = .current) -> (title: String, summary: String) {
        let dates = photos.map(\.asset.creationDate)
        let start = dates.min() ?? .now, end = dates.max() ?? .now
        let place = dominantLocation(photos)
        let month = start.formatted(.dateTime.month(.wide).year())
        let title = place.map { "\($0.components(separatedBy: ",").first ?? $0), \(month)" } ?? "Moments from \(month)"
        let range = calendar.isDate(start, inSameDayAs: end) ? start.formatted(date: .long, time: .omitted)
            : "\(start.formatted(date: .abbreviated, time: .omitted)) – \(end.formatted(date: .abbreviated, time: .omitted))"
        return (title, "\(photos.count) photo\(photos.count == 1 ? "" : "s") · \(range)")
    }

    static func dominantLocation(_ photos: [IndexedPhoto]) -> String? {
        Dictionary(grouping: photos.compactMap(\.locationName)) { $0 }.max { $0.value.count < $1.value.count }?.key
    }

    @Generable
    struct Caption {
        @Guide(description: "A warm title of at most six words") var title: String
        @Guide(description: "One sentence using only the supplied facts") var summary: String
    }

    static func describe(_ photos: [IndexedPhoto], threshold: Double) async -> (title: String, summary: String) {
        let fallback = template(photos)
        guard case .available = SystemLanguageModel.default.availability else { return fallback }
        var facts = ["Photo count: \(photos.count)", "Dates: \(fallback.summary)"]
        if let l = dominantLocation(photos) { facts.append("Place: \(l)") }
        let cats = Set(photos.flatMap { $0.categories(threshold: threshold) }).map(\.title).sorted().prefix(6)
        if !cats.isEmpty { facts.append("Detected subjects: \(cats.joined(separator: ", "))") }
        let session = LanguageModelSession(instructions: "You title photo memories. Use only the facts given. Never invent people, names, places, events, relationships or activities. If no place is given, don't mention one.")
        guard let r = try? await session.respond(to: facts.joined(separator: "\n"), generating: Caption.self) else { return fallback }
        let t = r.content.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? fallback : (t, r.content.summary)
    }

    static func suggestions(from photos: [IndexedPhoto], minimum: Int = 3) -> [[IndexedPhoto]] {
        events(photos).filter { $0.count >= minimum }.reversed()
    }
}
