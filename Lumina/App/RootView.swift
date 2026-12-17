import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var phase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @State private var onboarded = AppConfig.current.isDemo ? !ProcessInfo.processInfo.arguments.contains("-LuminaOnboarding") : UserDefaults.standard.bool(forKey: "onboarded")
    @AppStorage("appLock") private var appLock = false
    @State private var unlocked = false
    @State private var lockMessage: String?

    var body: some View {
        @Bindable var model = model
        content
            .preferredColorScheme(model.prefs.appearance == "light" ? .light : model.prefs.appearance == "dark" ? .dark : nil)
            .task {
                if model.deps.config.isDemo { model.defaults.set(onboarded, forKey: "onboarded") }
                await model.bootstrap()
                consumeAnalysisRequest()
            }
            .onOpenURL { router.handle($0) }
            .onChange(of: router.startAnalysisRequested) { consumeAnalysisRequest() }
            .onChange(of: phase) { _, new in
                switch new {
                case .active: Task { await model.becameActive() }
                case .background:
                    unlocked = false
                    BackgroundTaskService.schedule(enabled: model.prefs.backgroundProcessingEnabled && !model.deps.config.isDemo,
                                                   chargingOnly: model.defaults.object(forKey: "chargingOnly") as? Bool ?? true)
                default: break
                }
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(model.errorMessage ?? "") }
    }

    @ViewBuilder private var content: some View {
        if appLock && !unlocked && !model.deps.config.isDemo {
            EmptyStateView(symbol: "lock.fill", title: "Lumina is locked", message: lockMessage ?? "Authenticate to see your photos.", actionTitle: "Unlock") {
                Task {
                    let r = await BiometricLock.authenticate(reason: "Unlock Lumina")
                    unlocked = r.ok; lockMessage = r.message
                }
            }
        } else if !onboarded {
            OnboardingView {
                model.defaults.set(true, forKey: "onboarded")
                onboarded = true
            }
        } else {
            navigation
                #if os(iOS)
                .fullScreenCover(item: Bindable(model).viewer) { PhotoViewer(request: $0).environment(model) }
                #else
                .sheet(item: Bindable(model).viewer) { PhotoViewer(request: $0).environment(model) }
                #endif
        }
    }

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    @ViewBuilder private var navigation: some View {
        @Bindable var router = router
        if compact {
            TabView(selection: $router.section) {
                ForEach(AppSection.allCases) { s in
                    Tab(s.title, systemImage: s.symbol, value: s) { SectionStack(section: s) }
                }
            }
        } else {
            NavigationSplitView {
                List(selection: Binding(get: { router.section }, set: { if let v = $0 { router.section = v } })) {
                    ForEach(AppSection.allCases) { s in
                        Label(s.title, systemImage: s.symbol).tag(s)
                    }
                }
                .navigationTitle("Lumina")
                .navigationSplitViewColumnWidth(min: 190, ideal: 220)
            } detail: {
                SectionStack(section: router.section).id(router.section)
            }
        }
    }

    private func consumeAnalysisRequest() {
        guard router.startAnalysisRequested, model.loaded else { return }
        router.startAnalysisRequested = false
        model.prefs.scanningEnabled = true
        model.startAnalysis()
    }
}

struct SectionStack: View {
    @Environment(AppRouter.self) private var router
    let section: AppSection
    var body: some View {
        NavigationStack(path: router.binding(section)) {
            root.navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
    @ViewBuilder private var root: some View {
        switch section {
        case .home: HomeView()
        case .library: LibraryView()
        case .discover: DiscoverView()
        case .cleanup: CleanupView()
        case .settings: SettingsView()
        }
    }
}

struct RouteView: View {
    @Environment(AppModel.self) private var model
    let route: Route
    var body: some View {
        switch route {
        case .search(let q): SearchView(initial: q)
        case .category(let c): PhotoCollectionView(title: c.title, photos: model.photos(matching: .category(c)))
        case .builtInAlbum(let title):
            if let a = BuiltInAlbum.all.first(where: { $0.title == title }) { PhotoCollectionView(title: title, photos: model.photos(matching: a.rule)) }
            else { PhotoCollectionView(title: title, photos: BuiltInAlbum.weekendTrips(model.photos)) }
        case .smartAlbum(let id): SmartAlbumDetail(id: id)
        case .albums: AlbumsView()
        case .people: PeopleView()
        case .person(let id): PersonDetailView(id: id)
        case .places: PlacesView()
        case .memories: MemoriesView()
        case .memory(let id): MemoryPlayerView(id: id)
        case .duplicates: DuplicatesView()
        case .cleanupReview(let c): CleanupReviewView(category: c)
        case .storage: StorageView()
        case .assistant: AssistantView()
        case .documents: DocumentsView()
        case .largestVideos: PhotoCollectionView(title: "Largest Videos", photos: model.photos.filter { $0.asset.mediaType == .video }.sorted { $0.bytes > $1.bytes })
        }
    }
}
