import SwiftUI
import Observation

@MainActor @Observable
final class SearchViewModel {
    var text = ""
    var category: PhotoCategory?
    var media: MediaType?
    var favoritesOnly = false
    var useDates = false
    var from = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
    var to = Date.now
    var location = ""
    var sortByDate = false
    private(set) var results: [IndexedPhoto] = []
    private(set) var searching = false

    var hasQuery: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty || category != nil || media != nil || favoritesOnly || useDates || !location.isEmpty }

    var query: SearchQuery {
        var q = QueryParser().parse(text)
        if let category { q.categories.insert(category) }
        if let media { q.mediaType = media }
        if favoritesOnly { q.favoritesOnly = true }
        if useDates { q.dateRange = min(from, to)...max(from, to) }
        if !location.isEmpty { q.location = location }
        return q
    }

    var token: String { "\(text)|\(category?.rawValue ?? "")|\(media?.rawValue ?? "")|\(favoritesOnly)|\(useDates)|\(from)|\(to)|\(location)|\(sortByDate)" }

    /// Debounced: callers run this in a `.task(id:)` so a newer keystroke cancels it.
    func run(_ model: AppModel) async {
        guard hasQuery else { results = []; return }
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        searching = true
        let out = await model.search(query, sortByDate: sortByDate)
        guard !Task.isCancelled else { return }
        results = out; searching = false
    }
}

struct SearchView: View {
    @Environment(AppModel.self) private var model
    let initial: String
    @State private var vm = SearchViewModel()
    @State private var history: [String] = []
    @State private var showFilters = false
    @AppStorage("gridColumns") private var columns = 3

    private let suggestions = ["Receipts from January", "My favorite photos from 2025", "Photos of food from last month", "Mountain landscapes", "Screenshots from last week", "Dogs on the beach"]

    var body: some View {
        @Bindable var vm = vm
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SearchBar(text: $vm.text) { remember() }.padding(.horizontal)
                ScrollView(.horizontal) {
                    HStack {
                        FilterChip(title: "Filters", symbol: "slider.horizontal.3", isOn: showFilters) { showFilters.toggle() }
                        FilterChip(title: "Favorites", symbol: "heart", isOn: vm.favoritesOnly) { vm.favoritesOnly.toggle() }
                        ForEach(MediaType.allCases) { m in FilterChip(title: m.title, isOn: vm.media == m) { vm.media = vm.media == m ? nil : m } }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                if showFilters {
                    VStack(spacing: 12) {
                        Picker("Category", selection: $vm.category) {
                            Text("Any category").tag(PhotoCategory?.none)
                            ForEach(PhotoCategory.allCases) { Text($0.title).tag(PhotoCategory?.some($0)) }
                        }
                        Toggle("Date range", isOn: $vm.useDates)
                        if vm.useDates {
                            DatePicker("From", selection: $vm.from, displayedComponents: .date)
                            DatePicker("To", selection: $vm.to, displayedComponents: .date)
                        }
                        TextField("Location (needs place names, see Places)", text: $vm.location).textFieldStyle(.roundedBorder)
                        Toggle("Sort by date instead of relevance", isOn: $vm.sortByDate)
                    }
                    .padding(14).luminaCard().padding(.horizontal)
                }
                if !model.hasCLIP, vm.hasQuery {
                    Label("Matching categories, text in photos, dates and places.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
                }
                if !vm.hasQuery {
                    idle
                } else if vm.results.isEmpty {
                    if vm.searching { ProgressView().frame(maxWidth: .infinity).padding(40) }
                    else { EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try fewer words, a category, or a date like “last month”.") }
                } else {
                    Text("\(vm.results.count) result\(vm.results.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                        .accessibilityIdentifier("resultCount")
                    PhotoGrid(sections: [PhotoSection(id: "results", title: nil, photos: Array(vm.results.prefix(600)))], columns: $columns) { id in
                        remember()
                        model.viewer = ViewerRequest(ids: vm.results.map(\.id), start: id)
                    }
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Search")
        .task(id: vm.token) { await vm.run(model) }
        .onAppear {
            history = model.defaults.stringArray(forKey: "searchHistory") ?? []
            if vm.text.isEmpty { vm.text = initial }
        }
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !history.isEmpty {
                HStack {
                    Text("Recent").font(.headline)
                    Spacer()
                    Button("Clear history") { history = []; model.defaults.removeObject(forKey: "searchHistory") }.font(.subheadline)
                }
                ForEach(history, id: \.self) { h in
                    HStack {
                        Button { vm.text = h } label: { Label(h, systemImage: "clock") }.buttonStyle(.plain)
                        Spacer()
                        Button("Remove", systemImage: "xmark") { history.removeAll { $0 == h }; model.defaults.set(history, forKey: "searchHistory") }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Try").font(.headline)
            ForEach(suggestions, id: \.self) { s in
                Button { vm.text = s } label: { Label(s, systemImage: "sparkle.magnifyingglass") }.buttonStyle(.plain)
            }
            let trending = topCategories
            if !trending.isEmpty {
                Text("Trending in your library").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))]) {
                    ForEach(trending, id: \.0) { c, n in
                        Button { vm.category = c } label: { CategoryCard(category: c, count: n) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private var topCategories: [(PhotoCategory, Int)] {
        var counts: [PhotoCategory: Int] = [:]
        for p in model.photos.prefix(500) { for c in p.categories(threshold: model.prefs.confidenceThreshold) { counts[c, default: 0] += 1 } }
        return counts.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
    }

    private func remember() {
        let t = vm.text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        history.removeAll { $0 == t }
        history.insert(t, at: 0)
        history = Array(history.prefix(12))
        model.defaults.set(history, forKey: "searchHistory")
    }
}
