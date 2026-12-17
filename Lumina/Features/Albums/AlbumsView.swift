import SwiftUI

struct AlbumsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var editing: SmartAlbumInfo?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Your smart albums").font(.luminaSection)
                if model.smartAlbums.isEmpty {
                    Text("Combine categories, dates, places, people and quality into an album that keeps itself up to date.").foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(model.smartAlbums) { a in
                        Button { router.open(.smartAlbum(a.id)) } label: { SmartAlbumCard(album: a, photos: model.photos(matching: a.rule)) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { editing = a }
                                Button("Delete album", systemImage: "trash", role: .destructive) { Task { await model.deleteAlbum(a.id) } }
                            }
                    }
                }
                Text("Made by Lumina").font(.luminaSection)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(BuiltInAlbum.all) { a in
                        let photos = model.photos(matching: a.rule)
                        Button { router.open(.builtInAlbum(a.title)) } label: { AlbumCard(title: a.title, count: photos.count, coverID: photos.first?.id, symbol: a.symbol) }
                            .buttonStyle(.plain)
                    }
                    let trips = BuiltInAlbum.weekendTrips(model.photos)
                    Button { router.open(.builtInAlbum("Weekend Trips")) } label: { AlbumCard(title: "Weekend Trips", count: trips.count, coverID: trips.first?.id, symbol: "car") }
                        .buttonStyle(.plain)
                }
            }
            .padding(Theme.spacing)
        }
        .navigationTitle("Smart Albums")
        .toolbar {
            Button("New smart album", systemImage: "plus") { editing = SmartAlbumInfo(id: UUID(), title: "", rule: .all([.category(.nature)])) }
                .accessibilityIdentifier("newAlbumButton")
        }
        .sheet(item: $editing) { AlbumEditor(album: $0) }
    }
}

struct SmartAlbumDetail: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var editing: SmartAlbumInfo?
    @State private var confirmSystemAlbum = false
    var body: some View {
        if let album = model.smartAlbums.first(where: { $0.id == id }) {
            let photos = model.photos(matching: album.rule)
            PhotoCollectionView(title: album.title, photos: photos)
                .toolbar {
                    Menu("Album actions", systemImage: "ellipsis") {
                        Button("Edit rules", systemImage: "slider.horizontal.3") { editing = album }
                        Button("Save as album in Photos", systemImage: "photo.badge.plus") { confirmSystemAlbum = true }.disabled(photos.isEmpty)
                    }
                }
                .sheet(item: $editing) { AlbumEditor(album: $0) }
                .confirmationDialog("Create “\(album.title)” in your photo library with \(photos.count) items?", isPresented: $confirmSystemAlbum, titleVisibility: .visible) {
                    Button("Create album") {
                        Task { do { try await model.deps.repository.createAlbum(title: album.title, ids: photos.map(\.id)) } catch { model.report(error) } }
                    }
                } message: { Text("It will be a regular album and won't update automatically.") }
        } else {
            EmptyStateView(symbol: "rectangle.stack.badge.minus", title: "Album not found", message: "It may have been deleted.")
        }
    }
}

/// Flat rule builder: match all or any of a list of conditions, each optionally negated.
struct AlbumEditor: View {
    enum Kind: String, CaseIterable, Identifiable {
        case category = "Category", location = "Location", dates = "Date range", quality = "Quality score above", favorite = "Is a favorite", person = "Person", media = "Media type", text = "Text in photo"
        var id: String { rawValue }
    }
    struct Condition: Identifiable {
        let id = UUID()
        var kind: Kind = .category
        var exclude = false
        var category: PhotoCategory = .nature
        var text = ""
        var from = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
        var to = Date.now
        var quality = 80.0
        var person: UUID?
        var media: MediaType = .photo

        var rule: AlbumRule? {
            let base: AlbumRule?
            switch kind {
            case .category: base = .category(category)
            case .location: base = text.isEmpty ? nil : .location(text)
            case .text: base = text.isEmpty ? nil : .textContains(text)
            case .dates: base = .dateBetween(from, to)
            case .quality: base = .minQuality(quality)
            case .favorite: base = .favorite
            case .person: base = person.map { .person($0) }
            case .media: base = .media(media)
            }
            return exclude ? base.map { .not($0) } : base
        }

        init() {}
        init?(_ rule: AlbumRule) {
            var r = rule
            if case .not(let inner) = r { exclude = true; r = inner }
            switch r {
            case .category(let c): kind = .category; category = c
            case .location(let s): kind = .location; text = s
            case .textContains(let s): kind = .text; text = s
            case .dateBetween(let a, let b): kind = .dates; from = a; to = b
            case .minQuality(let q): kind = .quality; quality = q
            case .favorite: kind = .favorite
            case .person(let p): kind = .person; person = p
            case .media(let m): kind = .media; media = m
            default: return nil
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let album: SmartAlbumInfo
    @State private var title = ""
    @State private var matchAny = false
    @State private var conditions: [Condition] = []
    /// Parts of an existing rule that this flat editor can't display; preserved untouched.
    @State private var opaque: [AlbumRule] = []

    private var rule: AlbumRule? {
        let parts = conditions.compactMap(\.rule) + opaque
        guard !parts.isEmpty, conditions.allSatisfy({ $0.rule != nil }) else { return nil }
        return matchAny ? .any(parts) : .all(parts)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Album name", text: $title).accessibilityIdentifier("albumNameField")
                    Picker("Match", selection: $matchAny) {
                        Text("All conditions (AND)").tag(false)
                        Text("Any condition (OR)").tag(true)
                    }
                }
                ForEach($conditions) { $c in
                    Section {
                        Picker("Condition", selection: $c.kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }
                        switch c.kind {
                        case .category: Picker("Category", selection: $c.category) { ForEach(PhotoCategory.allCases) { Text($0.title).tag($0) } }
                        case .location: TextField("City or region", text: $c.text)
                        case .text: TextField("Keyword", text: $c.text)
                        case .dates:
                            DatePicker("From", selection: $c.from, displayedComponents: .date)
                            DatePicker("To", selection: $c.to, displayedComponents: .date)
                        case .quality:
                            VStack(alignment: .leading) {
                                Text("Score above \(Int(c.quality))")
                                Slider(value: $c.quality, in: 0...99, step: 1)
                            }
                        case .favorite: EmptyView()
                        case .person:
                            Picker("Person", selection: $c.person) {
                                Text("Choose…").tag(UUID?.none)
                                ForEach(model.people) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                        case .media: Picker("Type", selection: $c.media) { ForEach(MediaType.allCases) { Text($0.title).tag($0) } }
                        }
                        Toggle("Exclude photos that match", isOn: $c.exclude)
                        Button("Remove condition", role: .destructive) { conditions.removeAll { $0.id == c.id } }
                    }
                }
                Section {
                    Button("Add condition", systemImage: "plus") { conditions.append(Condition()) }
                } footer: {
                    if let rule { Text("\(model.photos(matching: rule).count) items match right now.") }
                    else { Text("Add at least one complete condition.") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(album.title.isEmpty ? "New Smart Album" : "Edit Smart Album")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let rule else { return }
                        let info = SmartAlbumInfo(id: album.id, title: title.trimmingCharacters(in: .whitespaces), rule: rule)
                        Task { await model.save(album: info); dismiss() }
                    }
                    .disabled(rule == nil || title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("saveAlbumButton")
                }
            }
        }
        .onAppear {
            title = album.title
            let parts: [AlbumRule]
            switch album.rule {
            case .all(let p): parts = p
            case .any(let p): parts = p; matchAny = true
            default: parts = [album.rule]
            }
            conditions = parts.compactMap(Condition.init)
            opaque = parts.filter { Condition($0) == nil }
        }
        #if os(macOS)
        .frame(width: 500, height: 600)
        #endif
    }
}
