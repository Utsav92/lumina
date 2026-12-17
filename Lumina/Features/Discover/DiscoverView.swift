import SwiftUI

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        ScrollView {
            if !model.access.canRead {
                PermissionView().padding(.top, 80)
            } else {
                VStack(alignment: .leading, spacing: 26) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        tile("Smart Albums", "rectangle.stack", .albums)
                        tile("Memories", "play.rectangle.on.rectangle", .memories)
                        tile("Places", "map", .places)
                        tile("People", "person.2", .people)
                        tile("Documents", "doc.text.viewfinder", .documents)
                        tile("Lumina AI", "sparkles", .assistant)
                        tile("Search", "magnifyingglass", .search(""))
                    }
                    let counts = categoryCounts
                    Text("Categories").font(.luminaSection)
                    if counts.isEmpty {
                        EmptyStateView(symbol: "square.grid.2x2", title: "No categories yet", message: "Categories appear as your photos are analyzed.", actionTitle: "Scan library") {
                            model.prefs.scanningEnabled = true; model.startAnalysis()
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                            ForEach(PhotoCategory.allCases.filter { counts[$0] != nil }) { c in
                                Button { router.open(.category(c)) } label: { CategoryCard(category: c, count: counts[c] ?? 0) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(Theme.spacing)
            }
        }
        .navigationTitle("Discover")
    }

    private var categoryCounts: [PhotoCategory: Int] {
        var out: [PhotoCategory: Int] = [:]
        for p in model.photos { for c in p.categories(threshold: model.prefs.confidenceThreshold) { out[c, default: 0] += 1 } }
        return out
    }

    private func tile(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { router.open(route) } label: {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Theme.gradient)
                Text(title).font(.headline)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
        .buttonStyle(.plain).luminaCard()
    }
}

/// Grid of an arbitrary set of photos; used by categories, albums, people and places.
struct PhotoCollectionView: View {
    @Environment(AppModel.self) private var model
    let title: String
    let photos: [IndexedPhoto]
    @AppStorage("gridColumns") private var columns = 3
    var body: some View {
        ScrollView {
            if photos.isEmpty {
                EmptyStateView(symbol: "photo", title: "Nothing here yet", message: "Matching photos will appear automatically as your library is analyzed.").padding(.top, 80)
            } else {
                PhotoGrid(sections: [PhotoSection(id: title, title: nil, photos: photos)], columns: $columns) { id in
                    model.viewer = ViewerRequest(ids: photos.map(\.id), start: id)
                }
            }
        }
        .navigationTitle(title)
    }
}

struct DocumentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var kind: DocumentKind = .receipt
    @State private var grouped: [DocumentKind: [IndexedPhoto]] = [:]
    @AppStorage("gridColumns") private var columns = 3
    var body: some View {
        ScrollView {
            Picker("Kind", selection: $kind) { ForEach(DocumentKind.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding()
            let items = grouped[kind] ?? []
            if !model.prefs.ocrEnabled {
                EmptyStateView(symbol: "text.viewfinder", title: "Text recognition is off", message: "Turn on OCR to organize receipts, cards, menus and documents.", actionTitle: "Turn on") {
                    model.prefs.ocrEnabled = true; model.startAnalysis()
                }
            } else if items.isEmpty {
                EmptyStateView(symbol: "doc.text.magnifyingglass", title: "No \(kind.rawValue.lowercased()) found", message: "They'll appear here once Lumina reads text that looks like one.")
            } else {
                PhotoGrid(sections: [PhotoSection(id: kind.id, title: nil, photos: items)], columns: $columns) { id in
                    model.viewer = ViewerRequest(ids: items.map(\.id), start: id)
                }
            }
        }
        .navigationTitle("Documents")
        .task(id: model.photos) {
            let input = model.photos
            grouped = await Task.detached {
                Dictionary(grouping: input.compactMap { p in p.ocrText.flatMap(DocumentClassifier.classify).map { ($0, p) } }) { $0.0 }.mapValues { $0.map(\.1) }
            }.value
        }
    }
}
