import Foundation

enum PhotoCategory: String, Codable, Sendable, CaseIterable, Identifiable {
    case people, animals, dogs, cats, food, nature, mountains, beaches, sunsets, architecture
    case vehicles, flowers, travel, documents, screenshots, receipts, technology, sports
    case wildlife, fashion, night

    var id: String { rawValue }
    var title: String { self == .night ? "Night Photography" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .people: "person.2.fill"
        case .animals: "pawprint.fill"
        case .dogs: "dog.fill"
        case .cats: "cat.fill"
        case .food: "fork.knife"
        case .nature: "leaf.fill"
        case .mountains: "mountain.2.fill"
        case .beaches: "beach.umbrella.fill"
        case .sunsets: "sunset.fill"
        case .architecture: "building.columns.fill"
        case .vehicles: "car.fill"
        case .flowers: "camera.macro"
        case .travel: "airplane"
        case .documents: "doc.text.fill"
        case .screenshots: "camera.viewfinder"
        case .receipts: "receipt.fill"
        case .technology: "laptopcomputer"
        case .sports: "figure.run"
        case .wildlife: "bird.fill"
        case .fashion: "tshirt.fill"
        case .night: "moon.stars.fill"
        }
    }
}

struct TagInfo: Codable, Hashable, Sendable {
    var label: String
    var confidence: Double
    var category: PhotoCategory?
    var isUserAssigned: Bool
    /// A user correction saying this category does NOT apply.
    var isRejected: Bool = false
}
