import SwiftUI
import Observation

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case home, library, discover, cleanup, settings
    var id: String { rawValue }
    var title: String { self == .cleanup ? "Clean Up" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "photo.on.rectangle.angled"
        case .discover: "sparkles"
        case .cleanup: "wand.and.sparkles"
        case .settings: "gearshape"
        }
    }
}

enum Route: Hashable {
    case search(String)
    case category(PhotoCategory)
    case builtInAlbum(String)
    case smartAlbum(UUID)
    case albums
    case people
    case person(UUID)
    case places
    case memories
    case memory(UUID)
    case duplicates
    case cleanupReview(CleanupCategory)
    case storage
    case assistant
    case documents
    case largestVideos
}

@MainActor @Observable
final class AppRouter {
    static let shared = AppRouter()
    var section: AppSection = .home
    /// One path per section, so switching sections preserves where you were.
    var paths: [AppSection: [Route]] = [:]
    var startAnalysisRequested = false
    var libraryFavoritesOnly = false

    func binding(_ s: AppSection) -> Binding<[Route]> {
        Binding(get: { self.paths[s] ?? [] }, set: { self.paths[s] = $0 })
    }

    func open(_ route: Route, in s: AppSection? = nil) {
        if let s { section = s }
        paths[section, default: []].append(route)
    }

    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "lumina", let host = url.host() else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func go(_ s: AppSection, _ r: [Route] = []) { section = s; paths[s] = r }
        switch host {
        case "home", "library", "discover", "cleanup", "settings": go(AppSection(rawValue: host) ?? .home)
        case "search": go(.home, [.search(items.first { $0.name == "q" }?.value ?? "")])
        case "duplicates": go(.cleanup, [.duplicates])
        case "favorites": libraryFavoritesOnly = true; go(.library)
        case "memories": go(.discover, [.memories])
        case "album":
            guard let id = UUID(uuidString: url.lastPathComponent) else { return false }
            go(.discover, [.smartAlbum(id)])
        case "category":
            guard let c = PhotoCategory(rawValue: url.lastPathComponent) else { return false }
            go(.discover, [.category(c)])
        case "analyze": startAnalysisRequested = true; go(.home)
        default: return false
        }
        return true
    }
}
