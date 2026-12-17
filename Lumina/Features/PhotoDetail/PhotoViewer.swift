import SwiftUI
import AVKit
import MapKit
import ImageIO
import UniformTypeIdentifiers
import PhotosUI

struct PhotoViewer: View {
    @Environment(AppModel.self) private var model
    let request: ViewerRequest
    @State private var current: String?
    @State private var showInfo = false
    @State private var share: ShareItems?
    @State private var confirmDelete = false
    @State private var zoomed = false
    @State private var editing: EditTarget?
    private struct EditTarget: Identifiable { let id: String }
    @State private var dragY: CGFloat = 0

    private var ids: [String] { request.ids.filter { model.byID[$0] != nil } }
    private var id: String { current ?? request.start }

    var body: some View {
        NavigationStack {
            pager
                .background(.black)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { model.viewer = nil }.accessibilityIdentifier("closeViewer")
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        #if os(macOS)
                        Button("Previous", systemImage: "chevron.left") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                        Button("Next", systemImage: "chevron.right") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                        #endif
                        let fav = model.byID[id]?.asset.isFavorite == true
                        Button(fav ? "Unfavorite" : "Favorite", systemImage: fav ? "heart.fill" : "heart") { Task { await model.toggleFavorite(id) } }
                        Button("Share", systemImage: "square.and.arrow.up") {
                            Task {
                                do { share = ShareItems(urls: [try await model.deps.repository.exportFile(for: id, allowNetwork: true)]) } catch { model.report(error) }
                            }
                        }
                        #if os(iOS)
                        if let type = model.byID[id]?.asset.mediaType, type != .video {
                            Button("Edit", systemImage: "slider.horizontal.3") { editing = EditTarget(id: id) }
                        }
                        #endif
                        Button("Info", systemImage: "info.circle") { showInfo = true }
                        Button("Delete", systemImage: "trash") { confirmDelete = true }
                    }
                }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showInfo) {
            if let p = model.byID[id] { PhotoInfoView(photoID: p.id) }
        }
        .sheet(item: $share) { ShareFilesSheet(items: $0) }
        #if os(iOS)
        .fullScreenCover(item: $editing) { t in
            PhotoEditorView(photoID: t.id) { model.viewer = nil }
        }
        #endif
        .confirmationDialog("Delete this item?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let target = id
                Task {
                    if await model.delete(ids: [target]) { model.viewer = nil }
                }
            }
        } message: { Text(model.deletionNote(for: [id])) }
        #if os(macOS)
        .frame(minWidth: 800, minHeight: 600)
        #endif
    }

    @ViewBuilder private var pager: some View {
        #if os(iOS)
        TabView(selection: Binding(get: { id }, set: { current = $0 })) {
            ForEach(ids, id: \.self) { pid in
                MediaPage(id: pid, active: pid == id, zoomed: $zoomed).tag(pid)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .offset(y: dragY)
        .simultaneousGesture(DragGesture(minimumDistance: 25)
            .onChanged { v in
                if !zoomed, v.translation.height > 0, v.translation.height > abs(v.translation.width) * 1.5 { dragY = v.translation.height }
            }
            .onEnded { _ in
                if dragY > 140 { model.viewer = nil }
                dragY = 0
            })
        #else
        MediaPage(id: id, active: true, zoomed: $zoomed).id(id)
        #endif
    }

    private func step(_ d: Int) {
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + d) else { return }
        current = ids[i + d]
    }
}

private struct MediaPage: View {
    @Environment(AppModel.self) private var model
    let id: String
    let active: Bool
    @Binding var zoomed: Bool
    @State private var image: CGImage?
    @State private var player: AVPlayer?
    @State private var live: SendableBox<PHLivePhoto>?
    @State private var error: String?
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else if let live {
                LivePhotoRepresentable(photo: live.value)
            } else if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .scaleEffect(scale).offset(offset)
                    .gesture(MagnifyGesture()
                        .onChanged { scale = min(6, max(1, baseScale * $0.magnification)); zoomed = scale > 1.01 }
                        .onEnded { _ in baseScale = scale; if scale <= 1.01 { reset() } })
                    .simultaneousGesture(scale > 1.01 ? DragGesture()
                        .onChanged { offset = CGSize(width: baseOffset.width + $0.translation.width, height: baseOffset.height + $0.translation.height) }
                        .onEnded { _ in baseOffset = offset } : nil)
                    .onTapGesture(count: 2) {
                        withAnimation(.spring) { if scale > 1.01 { reset() } else { scale = 2.5; baseScale = 2.5; zoomed = true } }
                    }
            } else if let error {
                EmptyStateView(symbol: "exclamationmark.icloud", title: "Can't show this item", message: error)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: id) { await load() }
        .onChange(of: active) { if !active { player?.pause(); reset() } }
        .onDisappear { player?.pause() }
    }

    private func reset() { scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero; zoomed = false }

    private func load() async {
        guard let p = model.byID[id] else { error = LuminaError.assetMissing.errorDescription; return }
        do {
            switch p.asset.mediaType {
            case .video:
                let item = try await model.deps.repository.videoItem(for: id, allowNetwork: true).value
                #if os(iOS)
                // Like Photos: a video the user opens has sound even with the ring switch on silent.
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                #endif
                player = AVPlayer(playerItem: item)
            case .livePhoto:
                #if os(iOS)
                if let repo = model.deps.repository as? PhotoKitRepository, let l = await repo.livePhoto(for: id) { live = l; return }
                #endif
                image = try await model.deps.photos.thumbnail(for: id, maxPixel: 2400, fill: false)
            case .photo:
                image = try await model.deps.photos.thumbnail(for: id, maxPixel: 2400, fill: false)
            }
        } catch is CancellationError {
        } catch let e { error = e.localizedDescription }
    }
}

#if os(iOS)
private struct LivePhotoRepresentable: UIViewRepresentable {
    let photo: PHLivePhoto
    func makeUIView(context: Context) -> PHLivePhotoView {
        let v = PHLivePhotoView()
        v.contentMode = .scaleAspectFit
        return v
    }
    func updateUIView(_ v: PHLivePhotoView, context: Context) { v.livePhoto = photo }
}
#else
private struct LivePhotoRepresentable: View {
    let photo: PHLivePhoto
    var body: some View { EmptyView() }
}
#endif

struct PhotoInfoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let photoID: String
    @State private var camera: [(String, String)] = []
    @State private var format: String?

    var body: some View {
        NavigationStack {
            Form {
                if let p = model.byID[photoID] {
                    Section("Details") {
                        LabeledContent("Created", value: p.asset.creationDate.formatted(date: .long, time: .shortened))
                        LabeledContent("Dimensions", value: "\(p.asset.width) × \(p.asset.height)")
                        if p.asset.mediaType == .video { LabeledContent("Length", value: Duration.seconds(p.asset.duration.rounded()).formatted(.time(pattern: .minuteSecond))) }
                        if let format { LabeledContent("Format", value: format) }
                        LabeledContent(p.measuredBytes == nil ? "Size (estimate)" : "Original size", value: p.bytes.byteString)
                        if p.asset.isRAW { LabeledContent("Capture", value: "RAW") }
                    }
                    if !camera.isEmpty {
                        Section("Camera") { ForEach(camera, id: \.0) { LabeledContent($0.0, value: $0.1) } }
                    }
                    if let q = p.quality, p.asset.mediaType != .video {
                        Section {
                            LabeledContent("Score", value: "\(Int(q.score)) / 100")
                            ForEach(q.explanations, id: \.self) { Text($0) }
                            if q.isBlurry, !p.recommendationDismissed {
                                Button("Dismiss this recommendation") { Task { await model.dismissRecommendation(photoID) } }
                            }
                        } header: { Text("Technical quality") } footer: { Text("A heuristic based on measurable properties. It isn't a judgment of the photo.") }
                    }
                    Section("Categories") {
                        let cats = p.categories(threshold: model.prefs.confidenceThreshold)
                        ForEach(cats.sorted { $0.rawValue < $1.rawValue }) { c in
                            HStack {
                                Label(c.title, systemImage: c.symbol)
                                Spacer()
                                Button("Not this", systemImage: "minus.circle") { Task { await model.setCategory(c, applies: false, id: photoID) } }
                                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                            }
                        }
                        Menu("Add a category") {
                            ForEach(PhotoCategory.allCases.filter { !cats.contains($0) }) { c in
                                Button(c.title) { Task { await model.setCategory(c, applies: true, id: photoID) } }
                            }
                        }
                    }
                    let detected = p.tags.filter { !$0.isUserAssigned && !$0.isRejected }
                    if !detected.isEmpty {
                        Section("Detected by the model") {
                            ForEach(Array(Set(detected.map(\.label))).sorted(), id: \.self) { label in
                                LabeledContent(label.replacingOccurrences(of: "_", with: " "), value: (detected.first { $0.label == label }?.confidence ?? 0).formatted(.percent.precision(.fractionLength(0))))
                            }
                        }
                    }
                    if let text = p.ocrText {
                        Section("Recognized text") {
                            Text(text).textSelection(.enabled).privacySensitive()
                            Button("Copy text", systemImage: "doc.on.doc") { Clipboard.copy(text) }
                            let e = TextEntities.detect(in: text)
                            ForEach(e.urls, id: \.self) { Label($0, systemImage: "link") }
                            ForEach(e.emails, id: \.self) { Label($0, systemImage: "envelope") }
                            ForEach(e.phones, id: \.self) { Label($0, systemImage: "phone") }
                            ForEach(e.dates, id: \.self) { Label($0, systemImage: "calendar") }
                            if let l = p.ocrLanguage { LabeledContent("Language", value: Locale.current.localizedString(forLanguageCode: l) ?? l) }
                        }
                    }
                    if let c = p.asset.coordinate {
                        Section(p.locationName ?? "Location") {
                            Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 1500, longitudinalMeters: 1500))) {
                                Marker("Photo", coordinate: c)
                            }
                            .frame(height: 190).listRowInsets(EdgeInsets())
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Info")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await loadCameraInfo() }
        }
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }

    private func loadCameraInfo() async {
        guard let url = try? await model.deps.repository.exportFile(for: photoID, allowNetwork: false) else { return }
        defer { try? FileManager.default.removeItem(at: url) }
        format = UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? url.pathExtension.uppercased()
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return }
        var out: [(String, String)] = []
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        if let m = tiff[kCGImagePropertyTIFFModel] as? String { out.append(("Camera", m)) }
        if let l = exif[kCGImagePropertyExifLensModel] as? String { out.append(("Lens", l)) }
        if let f = exif[kCGImagePropertyExifFNumber] as? Double { out.append(("Aperture", "ƒ/\(f.formatted())")) }
        if let t = exif[kCGImagePropertyExifExposureTime] as? Double, t > 0 { out.append(("Exposure", t < 1 ? "1/\(Int((1 / t).rounded())) s" : "\(t.formatted()) s")) }
        if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { out.append(("ISO", "\(iso)")) }
        camera = out
    }
}

enum Clipboard {
    @MainActor static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        // Recognized text may be sensitive: keep it off Universal Clipboard.
        UIPasteboard.general.setItems([[UTType.plainText.identifier: text]], options: [.localOnly: true])
        #endif
    }
}
