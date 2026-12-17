import Foundation
import Observation

@MainActor @Observable
final class LibraryViewModel {
    enum Grouping: String, CaseIterable, Identifiable {
        case year = "Years", month = "Months", day = "Days", none = "All"
        var id: String { rawValue }
    }
    enum Sort: String, CaseIterable, Identifiable {
        case newest = "Newest first", oldest = "Oldest first", largest = "Largest first", quality = "Quality score"
        var id: String { rawValue }
    }

    var grouping: Grouping = .month
    var sort: Sort = .newest
    var media: MediaType?
    var favoritesOnly = false
    var rawOnly = false
    var selecting = false
    var selection: Set<String> = []
    private(set) var sections: [PhotoSection] = []
    private(set) var limit = 600
    private var total = 0

    func rebuild(_ photos: [IndexedPhoto]) {
        var items = photos.filter { p in
            (media == nil || p.asset.mediaType == media) && (!favoritesOnly || p.asset.isFavorite) && (!rawOnly || p.asset.isRAW)
        }
        switch sort {
        case .newest: items.sort { $0.asset.creationDate > $1.asset.creationDate }
        case .oldest: items.sort { $0.asset.creationDate < $1.asset.creationDate }
        case .largest: items.sort { $0.bytes > $1.bytes }
        case .quality: items.sort { ($0.qualityScore ?? -1) > ($1.qualityScore ?? -1) }
        }
        total = items.count
        items = Array(items.prefix(limit))
        let chronological = sort == .newest || sort == .oldest
        guard grouping != .none, chronological else {
            sections = items.isEmpty ? [] : [PhotoSection(id: "all", title: nil, photos: items)]
            return
        }
        let style: Date.FormatStyle = switch grouping {
        case .year: .dateTime.year()
        case .month: .dateTime.month(.wide).year()
        default: .dateTime.month(.wide).day().year()
        }
        var out: [PhotoSection] = []
        var current: (title: String, photos: [IndexedPhoto])?
        for p in items {
            let t = p.asset.creationDate.formatted(style)
            if current?.title == t { current?.photos.append(p) } else {
                if let c = current { out.append(PhotoSection(id: c.title, title: c.title, photos: c.photos)) }
                current = (t, [p])
            }
        }
        if let c = current { out.append(PhotoSection(id: c.title, title: c.title, photos: c.photos)) }
        sections = out
    }

    /// Infinite scrolling: grows the window when the end sentinel appears.
    func loadMore(_ photos: [IndexedPhoto]) {
        guard limit < total else { return }
        limit += 600
        rebuild(photos)
    }

    var visibleIDs: [String] { sections.flatMap { $0.photos.map(\.id) } }
}
