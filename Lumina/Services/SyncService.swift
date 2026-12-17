import Foundation
import CloudKit
import Network
import os

/// Optional private-database sync of portable data only: a few preferences and smart album
/// definitions. Asset identifiers, people, faces and recognized text are never included.
/// Disabled unless the build sets LuminaCloudKitContainer in Info.plist and has the entitlement.
enum SyncService {
    static var containerID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "LuminaCloudKitContainer") as? String, !id.isEmpty else { return nil }
        return id
    }

    struct Payload: Codable, Sendable {
        struct Album: Codable, Sendable { var id: UUID; var title: String; var rule: AlbumRule }
        var confidenceThreshold: Double
        var appearance: String
        var albums: [Album]
    }

    static func isPortable(_ rule: AlbumRule) -> Bool {
        switch rule {
        case .person, .textContains: false
        case .all(let r), .any(let r): r.allSatisfy(isPortable)
        case .not(let r): isPortable(r)
        default: true
        }
    }

    static func payload(prefs: Preferences, albums: [SmartAlbumInfo]) -> Payload {
        Payload(confidenceThreshold: prefs.confidenceThreshold, appearance: prefs.appearance,
                albums: albums.filter { isPortable($0.rule) }.map { .init(id: $0.id, title: $0.title, rule: $0.rule) })
    }

    /// Merges remote albums into the local store (remote adds only), then uploads the union.
    static func sync(store: LibraryStore, prefs: Preferences) async throws {
        guard let containerID else { throw LuminaError.unsupported("This build isn't configured for iCloud sync. See SETUP.md.") }
        let db = CKContainer(identifier: containerID).privateCloudDatabase
        let id = CKRecord.ID(recordName: "lumina-portable-state")
        let record: CKRecord
        do { record = try await db.record(for: id) }
        catch let e as CKError where e.code == .unknownItem { record = CKRecord(recordType: "PortableState", recordID: id) }
        let local = try await store.smartAlbums()
        if let data = record.encryptedValues["payload"] as? Data {
            let remote = try JSONDecoder().decode(Payload.self, from: data)
            let known = Set(local.map(\.id))
            for a in remote.albums where !known.contains(a.id) && isPortable(a.rule) {
                try await store.upsertAlbum(SmartAlbumInfo(id: a.id, title: a.title, rule: a.rule))
            }
        }
        record.encryptedValues["payload"] = try JSONEncoder().encode(payload(prefs: prefs, albums: try await store.smartAlbums()))
        _ = try await db.save(record)
    }
}

/// Tracks whether the current network path is "expensive" (cellular or hotspot).
final class NetworkStatus: Sendable {
    static let shared = NetworkStatus()
    private let monitor = NWPathMonitor()
    private let expensive = OSAllocatedUnfairLock(initialState: true)
    private init() {
        monitor.pathUpdateHandler = { [expensive] path in
            let value = path.isExpensive || path.isConstrained || path.status != .satisfied
            expensive.withLock { $0 = value }
        }
        monitor.start(queue: DispatchQueue(label: "app.lumina.network"))
    }
    var allowsLargeDownloads: Bool { !expensive.withLock { $0 } }
}
