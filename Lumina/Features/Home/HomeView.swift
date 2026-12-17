import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var query = ""

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Good night"
        }
    }

    var body: some View {
        ScrollView {
            if !model.access.canRead {
                PermissionView().padding(.top, 80)
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    SearchBar(text: $query) { router.open(.search(query)) }
                    if model.isAnalyzing { AnalysisStatusCard() }
                    featured
                    insights
                    quickActions
                    strip("Recent Photos", Array(model.photos.prefix(15)))
                    people
                    places
                    strip("On This Day", model.photos(matching: .onThisDay))
                    suggestedAlbums
                    strip("Best Shots", Array(model.photos.filter { ($0.qualityScore ?? 0) > 0 && !$0.asset.isScreenshot }.sorted { ($0.qualityScore ?? 0) > ($1.qualityScore ?? 0) }.prefix(15)))
                    strip("Recently Added", Array(model.photos.sorted { $0.asset.modificationDate > $1.asset.modificationDate }.prefix(15)))
                    storage
                }
                .padding(Theme.spacing)
            }
        }
        .navigationTitle("Lumina")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline).foregroundStyle(.secondary)
                Text(greeting).font(.system(.largeTitle, design: .rounded, weight: .bold))
            }
            Spacer()
            #if os(iOS)
            CameraButton()
                .labelStyle(.iconOnly).font(.title2).buttonStyle(.glass).buttonBorderShape(.circle)
            #endif
            Button("Lumina AI", systemImage: "sparkles") { router.open(.assistant) }
                .labelStyle(.iconOnly).font(.title2).buttonStyle(.glass).buttonBorderShape(.circle)
            Button("Settings", systemImage: "person.crop.circle") { router.section = .settings }
                .labelStyle(.iconOnly).font(.title2).buttonStyle(.glass).buttonBorderShape(.circle)
        }
    }

    @ViewBuilder private var featured: some View {
        if let m = model.memories.first, let cover = m.assetIDs.first(where: { model.byID[$0] != nil }) {
            Button { router.open(.memory(m.id)) } label: {
                hero(id: cover, title: m.title, subtitle: [m.summary, m.locationName].compactMap { $0 }.joined(separator: " · "), action: "Play slideshow")
            }
            .buttonStyle(.plain)
        } else if let p = model.photos.first(where: { $0.asset.isFavorite }) ?? model.photos.first {
            Button { router.open(.memories) } label: {
                hero(id: p.id, title: "Create your first memory", subtitle: "Lumina can group trips and events into slideshows", action: "See suggestions")
            }
            .buttonStyle(.plain)
        }
    }

    private func hero(id: String, title: String, subtitle: String, action: String) -> some View {
        PhotoThumbnail(id: id, maxPixel: 1000)
            .frame(height: 250)
            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom))
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(.title2, design: .rounded, weight: .bold))
                    Text(subtitle).font(.footnote).opacity(0.85)
                    Label(action, systemImage: "play.fill").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7).background(.white.opacity(0.22), in: Capsule()).padding(.top, 4)
                }
                .foregroundStyle(.white).multilineTextAlignment(.leading).padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var insights: some View {
        let analyzed = model.photos.filter { !$0.stages.isEmpty }.count
        let blurry = model.cleanup.candidates[.blurry]?.count ?? 0
        let shots = model.photos.filter(\.asset.isScreenshot).count
        let cats = Set(model.photos.prefix(200).flatMap { $0.categories(threshold: model.prefs.confidenceThreshold) })
        return VStack(alignment: .leading, spacing: 12) {
            Text("AI Insights").font(.luminaSection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                AIInsightCard(value: "\(analyzed)", label: "Items analyzed", symbol: "checkmark.seal")
                AIInsightCard(value: model.duplicatesScanned ? "\(model.duplicates.count)" : "—", label: model.duplicatesScanned ? "Duplicate groups found" : "Duplicates not scanned yet", symbol: "square.on.square", tint: .luminaSecondary)
                AIInsightCard(value: "\(blurry)", label: "Possibly blurry photos", symbol: "drop.halffull", tint: .luminaWarning)
                AIInsightCard(value: "\(shots)", label: "Screenshots", symbol: "camera.viewfinder", tint: .luminaSecondary)
                AIInsightCard(value: model.cleanup.totalReclaimable.byteString, label: "Up to this much reviewable (estimate)", symbol: "internaldrive", tint: .luminaSuccess)
                AIInsightCard(value: "\(cats.count)", label: cats.isEmpty ? "Categories discovered" : "Categories: " + cats.map(\.title).sorted().prefix(3).joined(separator: ", "), symbol: "square.grid.2x2")
            }
        }
    }

    private var quickActions: some View {
        let actions: [(String, String, () -> Void)] = [
            ("Smart Search", "magnifyingglass", { router.open(.search("")) }),
            ("Find Duplicates", "square.on.square", { router.open(.duplicates) }),
            ("Review Blurry", "drop.halffull", { router.open(.cleanupReview(.blurry)) }),
            ("Smart Albums", "plus.rectangle.on.folder", { router.open(.albums) }),
            ("Scan Library", "arrow.clockwise", { model.prefs.scanningEnabled = true; model.startAnalysis() }),
            ("Explore Locations", "map", { router.open(.places) }),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            Text("Quick Actions").font(.luminaSection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(actions, id: \.0) { a in
                    Button(action: a.2) {
                        Label(a.0, systemImage: a.1).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).padding(13)
                    }
                    .buttonStyle(.plain).luminaCard()
                }
            }
        }
    }

    @ViewBuilder private func strip(_ title: String, _ photos: [IndexedPhoto]) -> some View {
        if !photos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.luminaSection)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(photos) { p in
                            Button { model.viewer = ViewerRequest(ids: photos.map(\.id), start: p.id) } label: {
                                PhotoThumbnail(id: p.id).frame(width: 132, height: 160).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain).accessibilityLabel(p.accessibilityDescription)
                        }
                    }
                }
                .scrollIndicators(.hidden).frame(height: 160)
            }
        }
    }

    @ViewBuilder private var people: some View {
        let visible = model.people.filter { !$0.isHidden }
        if !visible.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("People").font(.luminaSection)
                ScrollView(.horizontal) {
                    HStack { ForEach(visible) { p in Button { router.open(.person(p.id)) } label: { FaceGroupCard(person: p) }.buttonStyle(.plain) } }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder private var places: some View {
        let located = model.photos.filter { $0.asset.coordinate != nil }
        if !located.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Places").font(.luminaSection)
                Button { router.open(.places) } label: {
                    HStack {
                        Label("\(located.count) photos with a location", systemImage: "map.fill")
                        Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain).luminaCard()
            }
        }
    }

    @ViewBuilder private var suggestedAlbums: some View {
        let albums = BuiltInAlbum.all.map { ($0, model.photos(matching: $0.rule)) }.filter { !$0.1.isEmpty }
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Suggested Albums").font(.luminaSection)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 14) {
                        ForEach(albums, id: \.0.id) { a, photos in
                            Button { router.open(.builtInAlbum(a.title)) } label: {
                                AlbumCard(title: a.title, count: photos.count, coverID: photos.first?.id, symbol: a.symbol).frame(width: 150)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Storage Overview").font(.luminaSection)
            Button { router.open(.storage) } label: {
                HStack {
                    Label("Library size: \(model.photos.reduce(Int64(0)) { $0 + $1.bytes }.byteString)", systemImage: "internaldrive")
                    Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .buttonStyle(.plain).luminaCard()
        }
    }
}
