import SwiftUI
import Observation

/// Main-actor state shared by the feature view models. Heavy work is delegated to actors.
@MainActor @Observable
final class AppModel {
    let deps: DependencyContainer
    private(set) var access: LibraryAccess
    private(set) var photos: [IndexedPhoto] = []
    private(set) var byID: [String: IndexedPhoto] = [:]
    private(set) var loaded = false
    private(set) var progress = IndexProgress()
    private(set) var duplicates: [DuplicateSet] = []
    private(set) var duplicateScanRunning = false
    private(set) var duplicatesScanned = false
    private(set) var cleanup = CleanupPlan()
    private(set) var smartAlbums: [SmartAlbumInfo] = []
    private(set) var memories: [MemoryInfo] = []
    private(set) var people: [PersonInfo] = []
    private(set) var detectedFaceCount = 0
    private(set) var hasCLIP = false
    private(set) var hasFaceModel = false
    private(set) var hasCustomClassifier = false
    var errorMessage: String?
    var prefs = Preferences() {
        didSet {
            guard prefs != oldValue, prefsLoaded else { return }
            let p = prefs, store = deps.store
            Task { do { try await store.savePreferences(p) } catch { self.report(error) } }
        }
    }
    var viewer: ViewerRequest?

    private var prefsLoaded = false
    private var analysisTask: Task<Void, Never>?
    private var observeTask: Task<Void, Never>?
    private var clip: (any ImageTextEmbedding)?
    private var face: (any FaceEmbedding)?
    private var classifier: any ImageClassifying = VisionClassifier()

    var defaults: UserDefaults { deps.config.isDemo ? UserDefaults(suiteName: "app.lumina.photos.demo") ?? .standard : .standard }

    init(deps: DependencyContainer) {
        self.deps = deps
        access = deps.repository.access()
    }

    func report(_ error: Error) {
        if error is CancellationError { return }
        if let e = error as? LuminaError, e == .deletionCancelled { return }
        errorMessage = error.localizedDescription
    }

    // MARK: Lifecycle

    func bootstrap() async {
        guard !loaded else { return }
        do { prefs = try await deps.store.loadPreferences() } catch { report(error) }
        prefsLoaded = true
        reloadModels()
        access = deps.repository.access()
        if access.canRead { await refresh() }
        loaded = true
        if access.canRead, prefs.scanningEnabled, defaults.bool(forKey: "onboarded") { startAnalysis() }
    }

    func requestAccess() async {
        access = await deps.repository.requestAccess()
        if access.canRead {
            await refresh()
            if prefs.scanningEnabled, defaults.bool(forKey: "onboarded") { startAnalysis() }
        }
    }

    func becameActive() async {
        let new = deps.repository.access()
        let changed = new != access
        access = new
        guard loaded else { return }
        if !access.canRead { photos = []; byID = [:]; duplicates = []; cleanup = CleanupPlan(); return }
        if changed { await refresh() }
        if prefs.scanningEnabled, defaults.bool(forKey: "onboarded") { startAnalysis() }
    }

    func refresh() async {
        do {
            let assets = try await deps.repository.fetchAssets()
            var index = try await deps.store.loadIndex(box: deps.box)
            let live = Set(assets.map(\.id))
            let gone = index.keys.filter { !live.contains($0) }
            // Only prune with full access: under limited access "missing" may just mean "not shared".
            if !gone.isEmpty, access == .full {
                try await deps.store.remove(assetIDs: gone)
                await deps.featurePrints.remove(ids: gone); await deps.embeddings.remove(ids: gone)
            }
            let merged = assets.map { a -> IndexedPhoto in
                guard var p = index.removeValue(forKey: a.id) else { return IndexedPhoto(asset: a) }
                if abs(p.asset.modificationDate.timeIntervalSince(a.modificationDate)) > 1 { p.stages = []; p.contentHash = nil; p.measuredBytes = nil }
                p.asset = a
                return p
            }
            photos = merged
            byID = Dictionary(merged.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            duplicates = duplicates.compactMap { set in
                var s = set; s.members.removeAll { !live.contains($0.id) }
                return s.members.count > 1 && live.contains(s.recommendedID) ? s : nil
            }
            cleanup = CleanupPlanner.plan(photos: merged, duplicates: duplicates)
            smartAlbums = try await deps.store.smartAlbums()
            memories = try await deps.store.memories()
            people = try await deps.store.people()
            detectedFaceCount = try await deps.store.faceCount()
            WidgetPublisher.publish(self)
        } catch { report(error) }
        if observeTask == nil {
            let stream = deps.repository.changes()
            observeTask = Task { [weak self] in
                for await _ in stream {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard let self else { return }
                    await self.refresh()
                    if self.prefs.scanningEnabled, self.analysisTask == nil { self.startAnalysis() }
                }
            }
        }
    }

    // MARK: Analysis

    var options: AnalysisOptions {
        AnalysisOptions(classification: defaults.object(forKey: "classificationEnabled") as? Bool ?? true,
                        quality: defaults.object(forKey: "qualityEnabled") as? Bool ?? true,
                        ocr: prefs.ocrEnabled, faces: prefs.faceGroupingEnabled,
                        semantic: defaults.object(forKey: "semanticEnabled") as? Bool ?? true,
                        allowNetwork: defaults.bool(forKey: "allowICloudDownloads")
                            && (!(defaults.object(forKey: "wifiOnlyDownloads") as? Bool ?? true) || NetworkStatus.shared.allowsLargeDownloads),
                        speech: prefs.ocrEnabled && defaults.bool(forKey: "speechSearchEnabled"))
    }

    var isAnalyzing: Bool { analysisTask != nil }

    func startAnalysis() {
        guard analysisTask == nil, access.canRead else { return }
        analysisTask = Task { await self.analyze(); self.analysisTask = nil }
    }

    func analyze() async {
        let index = byID
        let assets = photos.map(\.asset)
        let indexer = deps.indexer
        await indexer.setPaused(false)
        do {
            try await indexer.run(assets: assets, index: index, options: options, classifier: classifier, clip: clip, face: face) { [weak self] p in
                await self?.setProgress(p)
            }
        } catch is CancellationError {
            progress.state = .idle
        } catch { report(error) }
        await refresh()
        if !Task.isCancelled { await measureSizes() }
    }

    private func setProgress(_ p: IndexProgress) {
        var p = p
        if progress.state == .paused, p.state == .running { p.state = .paused }
        progress = p
    }

    func togglePause() {
        let pause = progress.state != .paused
        progress.state = pause ? .paused : .running
        let indexer = deps.indexer
        Task { await indexer.setPaused(pause) }
    }

    func cancelAnalysis() async {
        let t = analysisTask
        t?.cancel()
        await t?.value
    }

    private func measureSizes() async {
        let missing = photos.filter { $0.measuredBytes == nil && !$0.stages.isEmpty }.map(\.id)
        for start in stride(from: 0, to: missing.count, by: 500) {
            let sizes = await deps.repository.originalBytes(for: Array(missing[start ..< min(start + 500, missing.count)]))
            guard !sizes.isEmpty, !Task.isCancelled else { return }
            do { try await deps.store.setMeasuredBytes(sizes) } catch { report(error); return }
            for (id, b) in sizes { byID[id]?.measuredBytes = b }
        }
        photos = photos.map { byID[$0.id] ?? $0 }
        cleanup = CleanupPlanner.plan(photos: photos, duplicates: duplicates)
    }

    func resolvePlaces() async {
        let pending = photos.filter { $0.asset.coordinate != nil && $0.locationName == nil }
        var names: [String: String] = [:]
        for p in pending {
            guard !Task.isCancelled, let lat = p.asset.latitude, let lon = p.asset.longitude else { break }
            if let n = await deps.locations.name(lat: lat, lon: lon) { names[p.id] = n }
        }
        guard !names.isEmpty else { return }
        do { try await deps.store.setLocationNames(names) } catch { report(error) }
        for (id, n) in names { byID[id]?.locationName = n }
        photos = photos.map { byID[$0.id] ?? $0 }
    }

    // MARK: Duplicates and cleanup

    func scanDuplicates() async {
        guard !duplicateScanRunning else { return }
        duplicateScanRunning = true
        defer { duplicateScanRunning = false }
        var snapshot = photos
        do {
            var hashes: [String: String] = [:]
            for bucket in DuplicateEngine.exactCandidates(snapshot) {
                for id in bucket where byID[id]?.contentHash == nil {
                    try Task.checkCancellation()
                    if let h = try? await deps.repository.contentHash(for: id, allowNetwork: options.allowNetwork) { hashes[id] = h }
                }
            }
            if !hashes.isEmpty {
                try await deps.store.setContentHashes(hashes)
                for (id, h) in hashes { byID[id]?.contentHash = h }
                photos = photos.map { byID[$0.id] ?? $0 }
                snapshot = photos
            }
            var prints: [String: [Float]] = [:]
            for p in snapshot { if let v = await deps.featurePrints.vector(for: p.id) { prints[p.id] = v } }
            let dismissed = try await deps.store.dismissedSignatures()
            let input = snapshot, printsCopy = prints
            let found = await Task.detached(priority: .userInitiated) {
                let exact = DuplicateEngine.exactSets(input)
                // Each level only reports groups not already explained by a stronger level.
                var claimed = Set(exact.flatMap { s in s.members.map(\.id).filter { $0 != s.recommendedID } })
                let similar = DuplicateEngine.similarSets(input.filter { !claimed.contains($0.id) }, prints: printsCopy)
                claimed.formUnion(similar.flatMap { s in s.members.map(\.id).filter { $0 != s.recommendedID } })
                let moments = DuplicateEngine.momentSets(input.filter { !claimed.contains($0.id) })
                return exact + similar + moments
            }.value
            duplicates = found.filter { !dismissed.contains($0.signature) }
            duplicatesScanned = true
            cleanup = CleanupPlanner.plan(photos: photos, duplicates: duplicates)
        } catch { report(error) }
    }

    func resolve(_ set: DuplicateSet, status: String) async {
        do {
            try await deps.store.recordDecision(set, status: status)
            duplicates.removeAll { $0.id == set.id }
            cleanup = CleanupPlanner.plan(photos: photos, duplicates: duplicates)
        } catch { report(error) }
    }

    func saveCapture(jpeg: Data) async {
        do {
            let store = deps.captures
            _ = try await Task.detached { try store.add(jpeg: jpeg) }.value
            await refresh()
            if prefs.scanningEnabled { startAnalysis() }
        } catch { report(error) }
    }

    func saveCapture(videoAt url: URL) async {
        do {
            try await deps.captures.add(videoAt: url)
            await refresh()
            if prefs.scanningEnabled { startAnalysis() }
        } catch {
            try? FileManager.default.removeItem(at: url)
            report(error)
        }
    }

    /// Explains what deleting these items means; captures have no Recently Deleted to recover from.
    func deletionNote(for ids: some Collection<String>) -> String {
        let captured = ids.count(where: CaptureStore.owns)
        let system = "Items from your photo library may stay in Recently Deleted for up to 30 days, and may also be removed from your other devices if you use iCloud Photos."
        guard captured > 0 else { return system }
        let own = captured == 1
            ? "1 item was taken in Lumina and exists only here. It will be deleted permanently."
            : "\(captured) items were taken in Lumina and exist only here. They will be deleted permanently."
        return captured == ids.count ? own : own + " " + system
    }

    /// The only path to deletion. Callers must have shown a review screen and confirmation first.
    @discardableResult
    func delete(ids: [String]) async -> Bool {
        do {
            try await deps.repository.delete(ids: ids)
            try await deps.store.remove(assetIDs: ids)
            await deps.featurePrints.remove(ids: ids); await deps.embeddings.remove(ids: ids)
            await refresh()
            return true
        } catch { report(error); return false }
    }

    func dismissRecommendation(_ id: String) async {
        do {
            try await deps.store.dismissRecommendation(id)
            byID[id]?.recommendationDismissed = true
            photos = photos.map { byID[$0.id] ?? $0 }
            cleanup = CleanupPlanner.plan(photos: photos, duplicates: duplicates)
        } catch { report(error) }
    }

    func toggleFavorite(_ id: String) async {
        guard let p = byID[id] else { return }
        do { try await deps.repository.setFavorite(!p.asset.isFavorite, id: id); await refresh() } catch { report(error) }
    }

    func setCategory(_ c: PhotoCategory, applies: Bool, id: String) async {
        guard let p = byID[id] else { return }
        do { try await deps.store.setUserCategory(c, applies: applies, asset: p.asset); await refresh() } catch { report(error) }
    }

    // MARK: Search

    func search(_ query: SearchQuery, sortByDate: Bool = false) async -> [IndexedPhoto] {
        var semantic: [String: Float] = [:]
        let text = (query.terms + query.categories.map(\.rawValue)).joined(separator: " ")
        if let clip, options.semantic, !text.isEmpty, let v = try? await clip.embed(text: query.raw) {
            for hit in await deps.embeddings.search(v, k: 600) {
                // A video matches as well as its best frame.
                let owner = hit.id.lastIndex(of: "#").map { String(hit.id[..<$0]) } ?? hit.id
                semantic[owner] = max(semantic[owner] ?? -1, hit.score)
            }
        }
        let input = photos, threshold = prefs.confidenceThreshold, sem = semantic
        let hits = await Task.detached(priority: .userInitiated) {
            let interval = Log.signposter.beginInterval("search")
            defer { Log.signposter.endInterval("search", interval) }
            return SearchEngine.search(query, in: input, semantic: sem, threshold: threshold)
        }.value
        let out = hits.compactMap { byID[$0.id] }
        return sortByDate ? out.sorted { $0.asset.creationDate > $1.asset.creationDate } : out
    }

    // MARK: Albums and memories

    func save(album: SmartAlbumInfo) async {
        do { try await deps.store.upsertAlbum(album); smartAlbums = try await deps.store.smartAlbums() } catch { report(error) }
    }
    func deleteAlbum(_ id: UUID) async {
        do { try await deps.store.deleteAlbum(id); smartAlbums = try await deps.store.smartAlbums() } catch { report(error) }
    }
    func photos(matching rule: AlbumRule) -> [IndexedPhoto] {
        photos.filter { rule.matches($0, threshold: prefs.confidenceThreshold) }
    }
    func createMemory(from selection: [IndexedPhoto]) async -> MemoryInfo? {
        let best = MemoryBuilder.bestPhotos(selection)
        guard !best.isEmpty else { errorMessage = "There are no photos to build a memory from."; return nil }
        let text = await MemoryBuilder.describe(best, threshold: prefs.confidenceThreshold)
        let m = MemoryInfo(title: text.title, summary: text.summary, assetIDs: best.map(\.id),
                           start: best.first?.asset.creationDate ?? .now, end: best.last?.asset.creationDate ?? .now,
                           locationName: MemoryBuilder.dominantLocation(best))
        do { try await deps.store.saveMemory(m); memories = try await deps.store.memories(); WidgetPublisher.publish(self); return m } catch { report(error); return nil }
    }
    func deleteMemory(_ id: UUID) async {
        do { try await deps.store.deleteMemory(id); memories = try await deps.store.memories() } catch { report(error) }
    }

    // MARK: People

    func clusterFaces() async {
        do {
            let faces = try await deps.store.ungroupedFaces()
            var usable: [FaceInfo] = [], vectors: [[Float]] = []
            for f in faces { if let v = await deps.faceVectors.vector(for: f.id.uuidString) { usable.append(f); vectors.append(v) } }
            let input = vectors
            let labels = await Task.detached { DBSCAN.cluster(vectors: input, minSimilarity: 0.45, minPoints: 2) }.value
            var groups: [Int: [UUID]] = [:]
            for (f, l) in zip(usable, labels) { if let l { groups[l, default: []].append(f.id) } }
            for ids in groups.values { try await deps.store.createGroup(name: "Unnamed person", faceIDs: ids) }
            await refresh()
        } catch { report(error) }
    }
    func renamePerson(_ id: UUID, to name: String) async {
        do { try await deps.store.updateGroup(id, name: name); await refresh() } catch { report(error) }
    }
    func setPerson(_ id: UUID, hidden: Bool) async {
        do { try await deps.store.updateGroup(id, hidden: hidden); await refresh() } catch { report(error) }
    }
    func mergePerson(_ source: UUID, into target: UUID) async {
        do { try await deps.store.merge(source, into: target); await refresh() } catch { report(error) }
    }
    func splitFaces(_ ids: [UUID]) async {
        do { try await deps.store.createGroup(name: "Unnamed person", faceIDs: ids); await refresh() } catch { report(error) }
    }
    func removeFaces(_ ids: [UUID]) async {
        do {
            try await deps.store.assign(faceIDs: ids, to: nil)
            await deps.faceVectors.remove(ids: ids.map(\.uuidString)); try await deps.faceVectors.flush()
            await refresh()
        } catch { report(error) }
    }

    // MARK: Models

    func reloadModels() {
        clip = deps.models.loadCLIP()
        face = deps.models.loadFace()
        let custom = deps.models.loadClassifier()
        classifier = custom ?? VisionClassifier()
        hasCLIP = clip != nil; hasFaceModel = face != nil; hasCustomClassifier = custom != nil
    }
    func installModel(_ kind: ModelManager.Kind, from url: URL) async {
        do {
            await cancelAnalysis()
            try await deps.models.install(kind, from: url)
            reloadModels()
            try await invalidate(kind)
        } catch { report(error) }
    }
    func removeModel(_ kind: ModelManager.Kind) async {
        do {
            await cancelAnalysis()
            try deps.models.remove(kind)
            reloadModels()
            try await invalidate(kind)
        } catch { report(error) }
    }
    private func invalidate(_ kind: ModelManager.Kind) async throws {
        switch kind {
        case .clip: try await deps.store.invalidateEmbeddings(); await deps.embeddings.clear()
        case .face: try await deps.store.deleteFaceData(); await deps.faceVectors.clear()
        case .classifier: try await deps.store.deleteAllAnalysis(); await deps.featurePrints.clear(); await deps.embeddings.clear(); await deps.faceVectors.clear()
        }
        await refresh()
    }
    func rebuildSearchIndex() async {
        await cancelAnalysis()
        do { try await deps.store.invalidateEmbeddings(); await deps.embeddings.clear(); await refresh(); startAnalysis() } catch { report(error) }
    }

    func syncNow() async {
        do {
            try await SyncService.sync(store: deps.store, prefs: prefs)
            smartAlbums = try await deps.store.smartAlbums()
        } catch { report(error) }
    }

    // MARK: Privacy controls

    func deleteFaceData() async {
        await cancelAnalysis()
        prefs.faceGroupingEnabled = false
        do { try await deps.store.deleteFaceData(); await deps.faceVectors.clear(); await refresh() } catch { report(error) }
    }
    func deleteOCRData() async {
        await cancelAnalysis()
        prefs.ocrEnabled = false
        defaults.set(false, forKey: "speechSearchEnabled")
        do { try await deps.store.deleteOCRData(); await refresh() } catch { report(error) }
    }
    func deleteAllAnalysis() async {
        await cancelAnalysis()
        prefs.scanningEnabled = false
        do {
            try await deps.store.deleteAllAnalysis()
            await deps.featurePrints.clear(); await deps.embeddings.clear(); await deps.faceVectors.clear()
            await deps.locations.clear()
            duplicates = []; duplicatesScanned = false; progress = IndexProgress()
            await refresh()
        } catch { report(error) }
    }
    func resetApp() async {
        await deleteAllAnalysis()
        do {
            try await deps.store.resetEverything()
            prefs = Preferences(); prefs.scanningEnabled = true
            for k in ["onboarded", "searchHistory", "appLock", "placeNames"] { defaults.removeObject(forKey: k) }
            WidgetPublisher.clear()
            await refresh()
        } catch { report(error) }
    }
    func clearCache() {
        deps.photos.clear()
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "LuminaShare"))
    }
}

struct ViewerRequest: Identifiable {
    let id = UUID()
    let ids: [String]
    let start: String
}
