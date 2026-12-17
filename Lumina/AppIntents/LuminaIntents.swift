import AppIntents
import SwiftData

/// Intents only navigate inside the app. Content is rendered by the app itself,
/// behind App Lock when that's enabled, and nothing is returned to Siri or Shortcuts.
struct SearchLuminaIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Lumina"
    static let description = IntentDescription("Search your photos in Lumina with natural language.")
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Search for") var query: String
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        r.section = .home; r.paths[.home] = [.search(query)]
        return .result()
    }
}

struct ShowFavoritePhotosIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Favorite Photos"
    static let supportedModes: IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        r.libraryFavoritesOnly = true; r.section = .library; r.paths[.library] = []
        return .result()
    }
}

struct ReviewDuplicatesIntent: AppIntent {
    static let title: LocalizedStringResource = "Review Duplicate Photos"
    static let supportedModes: IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        r.section = .cleanup; r.paths[.cleanup] = [.duplicates]
        return .result()
    }
}

struct StartAnalysisIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Library Analysis"
    static let supportedModes: IntentModes = .foreground
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        r.section = .home; r.paths[.home] = []; r.startAnalysisRequested = true
        return .result()
    }
}

enum CategoryOption: String, AppEnum {
    case people, animals, dogs, cats, food, nature, mountains, beaches, sunsets, architecture, vehicles, flowers, travel, documents, screenshots, receipts, technology, sports, wildlife, fashion, night
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Photo Category"
    static let caseDisplayRepresentations: [CategoryOption: DisplayRepresentation] = [
        .people: "People", .animals: "Animals", .dogs: "Dogs", .cats: "Cats", .food: "Food", .nature: "Nature", .mountains: "Mountains",
        .beaches: "Beaches", .sunsets: "Sunsets", .architecture: "Architecture", .vehicles: "Vehicles", .flowers: "Flowers", .travel: "Travel",
        .documents: "Documents", .screenshots: "Screenshots", .receipts: "Receipts", .technology: "Technology", .sports: "Sports",
        .wildlife: "Wildlife", .fashion: "Fashion", .night: "Night Photography",
    ]
}

struct OpenCategoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Photo Category"
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Category") var category: CategoryOption
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        if let c = PhotoCategory(rawValue: category.rawValue) { r.section = .discover; r.paths[.discover] = [.category(c)] }
        return .result()
    }
}

struct SmartAlbumEntity: AppEntity {
    let id: UUID
    let title: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Smart Album"
    static let defaultQuery = SmartAlbumQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct SmartAlbumQuery: EntityQuery {
    private func all() async throws -> [SmartAlbumEntity] {
        // Album names are user content: don't list them to the system while App Lock is on.
        guard !UserDefaults.standard.bool(forKey: "appLock"), !AppConfig.current.isDemo else { return [] }
        let store = LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: AppConfig.current.rootDirectory))
        return try await store.smartAlbums().map { SmartAlbumEntity(id: $0.id, title: $0.title) }
    }
    func entities(for identifiers: [UUID]) async throws -> [SmartAlbumEntity] { try await all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [SmartAlbumEntity] { try await all() }
}

struct OpenSmartAlbumIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Smart Album"
    static let supportedModes: IntentModes = .foreground
    @Parameter(title: "Album") var album: SmartAlbumEntity
    @MainActor func perform() async throws -> some IntentResult {
        let r = AppRouter.shared
        r.section = .discover; r.paths[.discover] = [.smartAlbum(album.id)]
        return .result()
    }
}

struct LuminaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SearchLuminaIntent(), phrases: ["Search \(.applicationName)", "Find photos in \(.applicationName)"], shortTitle: "Search", systemImageName: "magnifyingglass")
        AppShortcut(intent: ShowFavoritePhotosIntent(), phrases: ["Show my favorites in \(.applicationName)"], shortTitle: "Favorites", systemImageName: "heart")
        AppShortcut(intent: ReviewDuplicatesIntent(), phrases: ["Review duplicates in \(.applicationName)"], shortTitle: "Duplicates", systemImageName: "square.on.square")
        AppShortcut(intent: StartAnalysisIntent(), phrases: ["Scan my photos with \(.applicationName)"], shortTitle: "Analyze", systemImageName: "sparkles")
        AppShortcut(intent: OpenCategoryIntent(), phrases: ["Open \(\.$category) in \(.applicationName)"], shortTitle: "Category", systemImageName: "square.grid.2x2")
        AppShortcut(intent: OpenSmartAlbumIntent(), phrases: ["Open \(\.$album) in \(.applicationName)"], shortTitle: "Smart album", systemImageName: "rectangle.stack")
    }
}
