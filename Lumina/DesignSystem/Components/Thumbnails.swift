import SwiftUI

/// Loads its image when it appears and cancels the request when it disappears.
struct PhotoThumbnail: View {
    @Environment(AppModel.self) private var model
    let id: String
    var maxPixel = 400
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "exclamationmark.icloud").foregroundStyle(.secondary)
                } else {
                    LoadingSkeleton()
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: id) {
                failed = false
                do { image = try await model.deps.photos.thumbnail(for: id, maxPixel: maxPixel) }
                catch is CancellationError {}
                catch { failed = image == nil }
            }
    }
}

struct LoadingSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false
    var body: some View {
        Rectangle().fill(.quaternary).opacity(dim ? 0.45 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever()) { dim = true }
            }
            .accessibilityHidden(true)
    }
}

extension IndexedPhoto {
    var accessibilityDescription: String {
        let kind = asset.mediaType == .video ? "Video" : asset.isScreenshot ? "Screenshot" : "Photo"
        return "\(kind), \(asset.creationDate.formatted(date: .long, time: .shortened))\(asset.isFavorite ? ", favorite" : "")"
    }
}
