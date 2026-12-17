import Foundation

/// Minimal data the app hands to its widgets through the shared App Group container.
struct WidgetSnapshot: Codable, Sendable {
    var locked: Bool
    var photoOfDay: Data?
    var onThisDay: Data?
    var onThisDayCount: Int
    var memoryTitle: String?
    var memoryImage: Data?
    var analyzed: Int
    var total: Int

    static let group = "group.app.lumina.photos"
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "widget-snapshot.json")
    }
    static func load() -> WidgetSnapshot? {
        guard let url, let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
}
