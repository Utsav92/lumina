import Foundation
import CoreLocation

enum MediaType: String, Codable, Sendable, CaseIterable, Identifiable {
    case photo, video, livePhoto
    var id: String { rawValue }
    var title: String {
        switch self {
        case .photo: "Photos"
        case .video: "Videos"
        case .livePhoto: "Live Photos"
        }
    }
}

/// Sendable snapshot of a library asset. Holds a reference (identifier), never pixels.
struct AssetInfo: Identifiable, Hashable, Sendable {
    let id: String
    var creationDate: Date
    var modificationDate: Date
    var width: Int
    var height: Int
    var mediaType: MediaType
    var duration: TimeInterval = 0
    var latitude: Double?
    var longitude: Double?
    var isFavorite = false
    var isScreenshot = false
    var isScreenRecording = false
    var isRAW = false
    var burstID: String?
    var isHidden = false

    var pixelCount: Int { width * height }
    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Rough size used only when PhotoKit can't report the real resource size.
    var estimatedBytes: Int64 {
        switch mediaType {
        case .video: Int64(max(duration, 1) * Double(pixelCount) * 1.1)
        case .livePhoto: Int64(Double(pixelCount) * 0.25) + 3_000_000
        case .photo: Int64(Double(pixelCount) * (isScreenshot ? 0.15 : isRAW ? 2.0 : 0.25))
        }
    }
}

enum LibraryAccess: Sendable, Equatable {
    case notDetermined, full, limited, denied, restricted
    var canRead: Bool { self == .full || self == .limited }
}
