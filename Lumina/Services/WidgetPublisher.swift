import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if os(iOS)
import WidgetKit
#endif

@MainActor
enum WidgetPublisher {
    private static var task: Task<Void, Never>?

    static func clear() {
        #if os(iOS)
        task?.cancel()
        if let url = WidgetSnapshot.url { try? FileManager.default.removeItem(at: url) }
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func publish(_ model: AppModel) {
        #if os(iOS)
        // Demo content never reaches the home screen.
        guard !model.deps.config.isDemo, let url = WidgetSnapshot.url else { return }
        task?.cancel()
        let locked = model.defaults.bool(forKey: "appLock")
        let stills = model.photos.filter { $0.asset.mediaType != .video && !$0.asset.isScreenshot }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        let pool = stills.filter { $0.asset.isFavorite }.isEmpty ? stills : stills.filter { $0.asset.isFavorite }
        let ofDay = pool.isEmpty ? nil : pool[day % pool.count].id
        let past = model.photos(matching: .onThisDay)
        let memory = model.memories.first
        let analyzed = model.photos.filter { !$0.stages.isEmpty }.count, total = model.photos.count
        let service = model.deps.photos
        task = Task.detached(priority: .utility) {
            func jpeg(_ id: String?) async -> Data? {
                guard !locked, let id, let img = try? await service.thumbnail(for: id, maxPixel: 600) else { return nil }
                let out = NSMutableData()
                guard let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
                CGImageDestinationAddImage(d, img, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
                return CGImageDestinationFinalize(d) ? out as Data : nil
            }
            let snap = WidgetSnapshot(locked: locked, photoOfDay: await jpeg(ofDay), onThisDay: await jpeg(past.first?.id),
                                      onThisDayCount: locked ? 0 : past.count, memoryTitle: locked ? nil : memory?.title,
                                      memoryImage: await jpeg(memory?.assetIDs.first), analyzed: analyzed, total: total)
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(snap) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
}
