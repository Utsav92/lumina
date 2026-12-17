import Foundation

struct SearchHit: Identifiable, Sendable { let id: String; let score: Double }

/// Hard filters (date, media type, favorites, location) narrow the set; soft signals
/// (category, OCR/label text, embedding similarity) are combined into a relevance score.
enum SearchEngine {
    /// CLIP ViT-B/32 gives unrelated image-text pairs cosines of roughly 0.15...0.22 and real matches
    /// roughly 0.24...0.31, so a positive similarity alone says nothing. A photo counts as a visual
    /// match only above this floor and close to the best match for the query.
    static let semanticFloor = 0.23
    static let semanticMargin = 0.045

    static func search(_ q: SearchQuery, in photos: [IndexedPhoto], semantic: [String: Float], threshold: Double) -> [SearchHit] {
        let needle = q.textContains?.lowercased()
        let location = q.location?.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let hasSoft = !q.terms.isEmpty || !q.categories.isEmpty || needle != nil
        func passesFilters(_ p: IndexedPhoto) -> Bool {
            if let r = q.dateRange, !r.contains(p.asset.creationDate) { return false }
            if let t = q.mediaType, p.asset.mediaType != t { return false }
            if q.favoritesOnly, !p.asset.isFavorite { return false }
            if let location {
                guard let name = p.locationName?.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil), name.contains(location) else { return false }
            }
            return true
        }
        // The best match is taken among photos that can actually be returned.
        var best = -1.0
        if hasSoft, !semantic.isEmpty {
            for p in photos where passesFilters(p) {
                if let s = semantic[p.id] { best = max(best, Double(s)) }
            }
        }
        let semanticCutoff = max(semanticFloor, best - semanticMargin)
        var hits: [SearchHit] = []
        for p in photos where passesFilters(p) {
            var score = location == nil ? 0.0 : 0.5
            guard hasSoft else { hits.append(SearchHit(id: p.id, score: score + 0.1)); continue }
            let ocr = p.ocrText?.lowercased()
            if let needle {
                guard let ocr, ocr.contains(needle) else { continue }
                score += 1
            }
            if !q.categories.isEmpty {
                let have = p.categories(threshold: threshold)
                score += Double(q.categories.intersection(have).count) / Double(q.categories.count)
            }
            if !q.terms.isEmpty {
                var matched = 0.0
                for term in q.terms {
                    if let ocr, ocr.contains(term) { matched += 0.7 }
                    else if let best = p.tags.filter({ !$0.isRejected && $0.label.lowercased().contains(term) }).map(\.confidence).max() { matched += 0.5 + 0.5 * best }
                    else if p.locationName?.lowercased().contains(term) == true { matched += 0.6 }
                }
                score += matched / Double(q.terms.count)
            }
            if let s = semantic[p.id].map(Double.init), s >= semanticCutoff {
                score += min(1, (s - 0.17) / 0.13) * 1.5
            }
            if score > 0 { hits.append(SearchHit(id: p.id, score: score)) }
        }
        return hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
    }
}
