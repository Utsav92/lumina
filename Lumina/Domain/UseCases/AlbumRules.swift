import Foundation

indirect enum AlbumRule: Codable, Sendable, Hashable {
    case all([AlbumRule])
    case any([AlbumRule])
    case not(AlbumRule)
    case category(PhotoCategory)
    case dateBetween(Date, Date)
    case withinDays(Int)
    case onThisDay
    case location(String)
    case minQuality(Double)
    case favorite
    case person(UUID)
    case media(MediaType)
    case textContains(String)

    func matches(_ p: IndexedPhoto, threshold: Double, now: Date = .now, calendar: Calendar = .current) -> Bool {
        switch self {
        case .all(let r): !r.isEmpty && r.allSatisfy { $0.matches(p, threshold: threshold, now: now, calendar: calendar) }
        case .any(let r): r.contains { $0.matches(p, threshold: threshold, now: now, calendar: calendar) }
        case .not(let r): !r.matches(p, threshold: threshold, now: now, calendar: calendar)
        case .category(let c): p.categories(threshold: threshold).contains(c)
        case .dateBetween(let a, let b): p.asset.creationDate >= min(a, b) && p.asset.creationDate <= max(a, b)
        case .withinDays(let d): p.asset.creationDate >= now.addingTimeInterval(-Double(d) * 86_400)
        case .onThisDay:
            calendar.dateComponents([.month, .day], from: p.asset.creationDate) == calendar.dateComponents([.month, .day], from: now)
                && calendar.component(.year, from: p.asset.creationDate) < calendar.component(.year, from: now)
        case .location(let s): p.locationName?.localizedStandardContains(s) ?? false
        case .minQuality(let q): (p.qualityScore ?? -1) > q
        case .favorite: p.asset.isFavorite
        case .person(let id): p.personGroupIDs.contains(id)
        case .media(let m): p.asset.mediaType == m
        case .textContains(let s): p.ocrText?.localizedStandardContains(s) ?? false
        }
    }
}

struct BuiltInAlbum: Identifiable, Sendable {
    var id: String { title }
    let title: String
    let symbol: String
    let rule: AlbumRule

    static let all: [BuiltInAlbum] = [
        .init(title: "My Pets", symbol: "pawprint.fill", rule: .any([.category(.dogs), .category(.cats)])),
        .init(title: "Favorite Landscapes", symbol: "mountain.2.fill", rule: .all([.favorite, .any([.category(.nature), .category(.mountains), .category(.beaches)])])),
        .init(title: "Food Adventures", symbol: "fork.knife", rule: .category(.food)),
        .init(title: "Family Moments", symbol: "person.3.fill", rule: .category(.people)),
        .init(title: "Beautiful Sunsets", symbol: "sunset.fill", rule: .category(.sunsets)),
        .init(title: "Travel Memories", symbol: "airplane", rule: .category(.travel)),
        .init(title: "Documents", symbol: "doc.text.fill", rule: .category(.documents)),
        .init(title: "Receipts", symbol: "receipt.fill", rule: .any([.category(.receipts), .all([.textContains("total"), .textContains("receipt")])])),
        .init(title: "Screenshots", symbol: "camera.viewfinder", rule: .category(.screenshots)),
        .init(title: "Best Shots", symbol: "star.fill", rule: .all([.minQuality(70), .not(.category(.screenshots))])),
        .init(title: "Night Photography", symbol: "moon.stars.fill", rule: .category(.night)),
        .init(title: "Recently Captured", symbol: "clock.fill", rule: .withinDays(30)),
        .init(title: "On This Day", symbol: "calendar", rule: .onThisDay),
    ]

    /// Weekend Trips needs a calendar test as well as a location, so it isn't a plain rule.
    static func weekendTrips(_ photos: [IndexedPhoto], calendar: Calendar = .current) -> [IndexedPhoto] {
        photos.filter { $0.asset.coordinate != nil && calendar.isDateInWeekend($0.asset.creationDate) }
    }
}
