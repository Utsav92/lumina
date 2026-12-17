import SwiftUI

struct StorageView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let photos = model.photos
        let total = photos.reduce(Int64(0)) { $0 + $1.bytes }
        let measured = photos.filter { $0.measuredBytes != nil }.count
        let a = model.cleanup.attributedBytes
        func v(_ c: CleanupCategory) -> Int64 { a[c] ?? 0 }
        return List {
            Section("Library") {
                LabeledContent("Photos", value: "\(photos.filter { $0.asset.mediaType != .video }.count)")
                LabeledContent("Videos", value: "\(photos.filter { $0.asset.mediaType == .video }.count)")
                LabeledContent(measured == photos.count && !photos.isEmpty ? "Original size" : "Estimated size", value: total.byteString)
            }
            Section {
                StorageProgressBar(segments: [
                    .init(label: "Exact duplicates", bytes: v(.exact), color: .luminaPrimary),
                    .init(label: "Similar photos", bytes: v(.similar) + v(.bursts), color: .luminaSecondary),
                    .init(label: "Screenshots and recordings", bytes: v(.screenshots) + v(.screenRecordings), color: .luminaWarning),
                    .init(label: "Large videos", bytes: v(.largeVideos), color: .luminaDestructive),
                    .init(label: "Low quality", bytes: v(.blurry) + v(.lowResolution), color: .luminaSuccess),
                ], total: total)
                .padding(.vertical, 6)
            } header: { Text("Worth a look") } footer: {
                Text("Each item is counted in one category only.")
            }
            Section {
                LabeledContent("Estimated reclaimable", value: model.cleanup.totalReclaimable.byteString)
            } footer: {
                Text("\(measured) of \(photos.count) items have their original size reported by PhotoKit (available on iOS and macOS 27). The rest are estimated from resolution and duration. Original size is not the same as space used on this device: iCloud Photos can keep smaller local versions.")
            }
        }
        .navigationTitle("Storage")
    }
}
