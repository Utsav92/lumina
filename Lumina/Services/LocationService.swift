import Foundation
import MapKit

/// Reverse geocodes photo coordinates (never the device's location). Results are cached
/// by ~1 km cell and requests are spaced out to respect Apple's rate limits.
actor LocationService {
    private var cache: [String: String]
    private let url: URL
    private var lastRequest = Date.distantPast
    private let spacing: TimeInterval = 1.5

    init(directory: URL) {
        url = directory.appending(path: "geocode-cache.json")
        cache = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))) ?? [:]
    }

    static func key(lat: Double, lon: Double) -> String { String(format: "%.2f,%.2f", lat, lon) }

    func name(lat: Double, lon: Double) async -> String? {
        let k = Self.key(lat: lat, lon: lon)
        if let hit = cache[k] { return hit }
        let wait = spacing - Date.now.timeIntervalSince(lastRequest)
        lastRequest = .now.addingTimeInterval(max(0, wait))
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        guard !Task.isCancelled, let name = await Self.lookup(lat: lat, lon: lon) else { return nil }
        cache[k] = name
        try? JSONEncoder().encode(cache).write(to: url, options: .atomic)
        return name
    }

    @MainActor private static func lookup(lat: Double, lon: Double) async -> String? {
        guard let req = MKReverseGeocodingRequest(location: CLLocation(latitude: lat, longitude: lon)),
              let item = try? await req.mapItems.first, let a = item.addressRepresentations else { return nil }
        let parts = [a.cityName, a.regionName].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    func clear() { cache = [:]; try? FileManager.default.removeItem(at: url) }
}
