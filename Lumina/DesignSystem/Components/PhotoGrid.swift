import SwiftUI

private struct CellFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { _, b in b } }
}

struct PhotoSection: Identifiable {
    let id: String
    let title: String?
    let photos: [IndexedPhoto]
}

/// Lazy, sectioned photo grid with preheating, pinch-to-change density, and drag selection.
struct PhotoGrid: View {
    @State private var shareItems: ShareItems?
    @Environment(AppModel.self) private var model
    let sections: [PhotoSection]
    /// 0 means adaptive.
    @Binding var columns: Int
    var selecting = false
    @Binding var selection: Set<String>
    var onOpen: (String) -> Void

    @State private var frames: [String: CGRect] = [:]
    @State private var dragAdds: Bool?
    @State private var pinchBase: Int?

    init(sections: [PhotoSection], columns: Binding<Int>, selecting: Bool = false, selection: Binding<Set<String>> = .constant([]), onOpen: @escaping (String) -> Void) {
        self.sections = sections; _columns = columns; self.selecting = selecting; _selection = selection; self.onOpen = onOpen
    }

    private var gridItems: [GridItem] {
        columns == 0 ? [GridItem(.adaptive(minimum: 130, maximum: 220), spacing: 2)]
            : Array(repeating: GridItem(.flexible(), spacing: 2), count: columns)
    }

    var body: some View {
        content.sheet(item: $shareItems) { ShareFilesSheet(items: $0) }
    }

    @ViewBuilder private var content: some View {
        LazyVGrid(columns: gridItems, spacing: 2, pinnedViews: [.sectionHeaders]) {
            ForEach(sections) { section in
                Section {
                    ForEach(section.photos) { p in cell(p, in: section) }
                } header: {
                    if let title = section.title {
                        Text(title).font(.headline)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .luminaGlass()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
        .coordinateSpace(.named("grid"))
        .onPreferenceChange(CellFrames.self) { value in
            MainActor.assumeIsolated { frames = value }
        }
        .gesture(MagnifyGesture()
            .onChanged { v in
                let base = pinchBase ?? (columns == 0 ? 3 : columns)
                pinchBase = base
                let target = min(5, max(2, Int((Double(base) / v.magnification).rounded())))
                if target != columns { columns = target }
            }
            .onEnded { _ in pinchBase = nil })
    }

    private func cell(_ p: IndexedPhoto, in section: PhotoSection) -> some View {
        let chosen = selection.contains(p.id)
        return PhotoThumbnail(id: p.id)
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) { badges(p) }
            .overlay(alignment: .topTrailing) {
                if selecting {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.title3).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, chosen ? Color.luminaPrimary : .black.opacity(0.25))
                        .padding(5)
                }
            }
            .opacity(selecting && chosen ? 0.78 : 1)
            .background {
                if selecting {
                    GeometryReader { g in Color.clear.preference(key: CellFrames.self, value: [p.id: g.frame(in: .named("grid"))]) }
                }
            }
            .onTapGesture {
                if selecting { toggle(p.id) } else { onOpen(p.id) }
            }
            .gesture(selecting ? dragSelect : nil)
            .onAppear { preheat(around: p.id, in: section, start: true) }
            .onDisappear { preheat(around: p.id, in: section, start: false) }
            .onDrag {
                let provider = NSItemProvider()
                let repo = model.deps.repository, id = p.id
                provider.registerFileRepresentation(for: .item, visibility: .all) { done in
                    let box = SendableBox(done)
                    Task {
                        do { box.value(try await repo.exportFile(for: id, allowNetwork: false), false, nil) }
                        catch { box.value(nil, false, error) }
                    }
                    return nil
                }
                return provider
            }
            .contextMenu {
                Button(p.asset.isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: p.asset.isFavorite ? "heart.slash" : "heart") {
                    Task { await model.toggleFavorite(p.id) }
                }
                Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") { onOpen(p.id) }
                Button("Share", systemImage: "square.and.arrow.up") {
                    Task {
                        do { shareItems = ShareItems(urls: [try await model.deps.repository.exportFile(for: p.id, allowNetwork: true)]) } catch { model.report(error) }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(p.accessibilityDescription)
            .accessibilityAddTraits(selecting && chosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { if selecting { toggle(p.id) } else { onOpen(p.id) } }
            .accessibilityIdentifier("photoCell")
    }

    private func badges(_ p: IndexedPhoto) -> some View {
        HStack(spacing: 4) {
            if p.asset.isFavorite { Image(systemName: "heart.fill") }
            if p.asset.isRAW { Text("RAW") }
            if p.asset.burstID != nil { Image(systemName: "square.stack.3d.down.right") }
            if p.asset.mediaType == .livePhoto { Image(systemName: "livephoto") }
            if p.asset.mediaType == .video { Text(Duration.seconds(p.asset.duration).formatted(.time(pattern: .minuteSecond))) }
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 2)
        .padding(5)
    }

    private func toggle(_ id: String) {
        if selection.remove(id) == nil { selection.insert(id) }
    }

    private var dragSelect: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .named("grid"))
            .onChanged { v in
                guard let id = frames.first(where: { $0.value.contains(v.location) })?.key else { return }
                if dragAdds == nil {
                    let origin = frames.first { $0.value.contains(v.startLocation) }?.key ?? id
                    dragAdds = !selection.contains(origin)
                }
                if dragAdds == true { selection.insert(id) } else { selection.remove(id) }
            }
            .onEnded { _ in dragAdds = nil }
    }

    private func preheat(around id: String, in section: PhotoSection, start: Bool) {
        // Every 12th cell manages a window of the cells that follow it.
        guard let i = section.photos.firstIndex(where: { $0.id == id }), i % 12 == 0 else { return }
        let ids = section.photos[i ..< min(i + 24, section.photos.count)].map(\.id)
        if start { model.deps.repository.startCaching(ids: ids, maxPixel: 400) }
        else { model.deps.repository.stopCaching(ids: ids, maxPixel: 400) }
    }
}
