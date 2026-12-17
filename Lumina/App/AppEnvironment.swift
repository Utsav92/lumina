import SwiftUI
import Observation
import SwiftData
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Persisted user preferences (backed by the UserPreferences SwiftData entity).
struct Preferences: Sendable, Equatable {
    var scanningEnabled = true
    var faceGroupingEnabled = false
    var ocrEnabled = true
    var backgroundProcessingEnabled = true
    var cloudSyncEnabled = false
    var appearance = "system"
    var confidenceThreshold = 0.3
}

extension LibraryStore {
    func loadPreferences() throws -> Preferences {
        guard let p = try modelContext.fetch(FetchDescriptor<UserPreferences>()).first else { return Preferences() }
        return Preferences(scanningEnabled: p.scanningEnabled, faceGroupingEnabled: p.faceGroupingEnabled, ocrEnabled: p.ocrEnabled,
                           backgroundProcessingEnabled: p.backgroundProcessingEnabled, cloudSyncEnabled: p.cloudSyncEnabled,
                           appearance: p.appearance, confidenceThreshold: p.confidenceThreshold)
    }
    func savePreferences(_ v: Preferences) throws {
        let p: UserPreferences
        if let e = try modelContext.fetch(FetchDescriptor<UserPreferences>()).first { p = e } else { p = UserPreferences(); modelContext.insert(p) }
        p.scanningEnabled = v.scanningEnabled; p.faceGroupingEnabled = v.faceGroupingEnabled; p.ocrEnabled = v.ocrEnabled
        p.backgroundProcessingEnabled = v.backgroundProcessingEnabled; p.cloudSyncEnabled = v.cloudSyncEnabled
        p.appearance = v.appearance; p.confidenceThreshold = v.confidenceThreshold
        try modelContext.save()
    }
}
