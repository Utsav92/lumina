import Foundation
import Vision
import CoreGraphics

struct AnalysisOptions: Sendable {
    var classification = true
    var quality = true
    var ocr = true
    var faces = false
    var semantic = true
    var allowNetwork = false
    var speech = false
}

struct IndexProgress: Sendable, Equatable {
    enum State: Sendable, Equatable { case idle, running, paused, finished, waiting(String) }
    var state: State = .idle
    var total = 0
    var analyzed = 0
    var failed = 0
    var cloudOnly = 0
    var remaining: Int { max(0, total - analyzed - failed - cloudOnly) }
    var fraction: Double { total == 0 ? 0 : Double(analyzed + failed + cloudOnly) / Double(total) }
}

/// Coordinates incremental analysis. All inference happens off the main actor,
/// with bounded concurrency and a persisted checkpoint after every batch.
actor IndexingService {
    private let repository: any PhotoLibraryRepository
    private let store: LibraryStore
    private let box: SecureBox
    private let featurePrints: VectorStore
    private let embeddings: VectorStore
    private let faceVectors: VectorStore
    private var paused = false
    private var running = false
    private var memoryPressure = false

    init(repository: any PhotoLibraryRepository, store: LibraryStore, box: SecureBox, featurePrints: VectorStore, embeddings: VectorStore, faceVectors: VectorStore) {
        self.repository = repository; self.store = store; self.box = box
        self.featurePrints = featurePrints; self.embeddings = embeddings; self.faceVectors = faceVectors
    }

    func setPaused(_ value: Bool) { paused = value }
    var isRunning: Bool { running }

    static func required(for asset: AssetInfo, options: AnalysisOptions, hasCLIP: Bool) -> AnalysisStages {
        var s: AnalysisStages = [.visualHash, .featurePrint]
        if options.quality { s.insert(.quality) }
        if asset.mediaType == .video {
            // Labels, text and embeddings come from frames across the whole video.
            if options.classification || options.ocr || (options.semantic && hasCLIP) { s.insert(.videoContent) }
            if options.classification { s.insert(.classification) }
            if options.ocr { s.insert(.ocr) }
            if options.speech { s.formUnion([.speech, .videoContent]) }
        } else {
            if options.classification { s.insert(.classification) }
            if options.ocr { s.insert(.ocr) }
            if options.faces { s.insert(.faces) }
        }
        if options.semantic, hasCLIP { s.insert(.embedding) }
        return s
    }

    /// Stages still owed for an asset. An edited asset owes everything again.
    static func missing(for asset: AssetInfo, indexed: IndexedPhoto?, options: AnalysisOptions, hasCLIP: Bool) -> AnalysisStages {
        let need = required(for: asset, options: options, hasCLIP: hasCLIP)
        guard let indexed, abs(indexed.asset.modificationDate.timeIntervalSince(asset.modificationDate)) <= 1 else { return need }
        var owed = need.subtracting(indexed.stages)
        // A video's labels, text and transcript are written together, so they are redone together.
        if asset.mediaType == .video, !owed.isDisjoint(with: [.classification, .ocr, .embedding, .speech, .videoContent]) {
            owed.formUnion(need.intersection([.classification, .ocr, .embedding, .speech, .videoContent]))
        }
        return owed
    }

    private func throttle() async throws {
        while true {
            try Task.checkCancellation()
            let thermal = ProcessInfo.processInfo.thermalState
            if paused || thermal == .critical || memoryPressure {
                try await Task.sleep(for: .milliseconds(400))
            } else { return }
        }
    }

    private func setMemoryPressure(_ v: Bool) { memoryPressure = v }

    func run(assets: [AssetInfo], index: [String: IndexedPhoto], options: AnalysisOptions,
             classifier: any ImageClassifying, clip: (any ImageTextEmbedding)?, face: (any FaceEmbedding)?,
             progress: @escaping @Sendable (IndexProgress) async -> Void) async throws {
        guard !running else { return }
        running = true
        defer { running = false }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical])
        defer { source.cancel(); memoryPressure = false }
        source.setEventHandler { [weak self, weak source] in
            guard let event = source?.data else { return }
            let high = event.contains(.critical)
            Task { [weak self] in await self?.setMemoryPressure(high) }
        }
        source.activate()

        let work = assets.compactMap { a -> (AssetInfo, AnalysisStages)? in
            let m = Self.missing(for: a, indexed: index[a.id], options: options, hasCLIP: clip != nil)
            return m.isEmpty ? nil : (a, m)
        }
        var p = IndexProgress(state: .running, total: assets.count, analyzed: assets.count - work.count)
        await progress(p)
        let batchSize = 24
        var start = 0
        while start < work.count {
            try await throttle()
            let info = ProcessInfo.processInfo
            let width = info.isLowPowerModeEnabled || info.thermalState == .serious ? 1 : min(4, max(2, info.activeProcessorCount / 2))
            let batch = Array(work[start ..< min(start + batchSize, work.count)])
            let interval = Log.signposter.beginInterval("analysis-batch")
            var results: [AnalysisResult] = []
            try await withThrowingTaskGroup(of: Outcome.self) { group in
                var next = 0
                func add() {
                    let (asset, stages) = batch[next]; next += 1
                    group.addTask { [self] in await analyze(asset, stages: stages, options: options, classifier: classifier, clip: clip, face: face) }
                }
                while next < min(width, batch.count) { add() }
                while let outcome = try await group.next() {
                    switch outcome {
                    case .done(let r, let complete):
                        results.append(r)
                        if complete { p.analyzed += 1 } else { p.failed += 1 }
                    case .cloudOnly: p.cloudOnly += 1
                    case .failed: p.failed += 1
                    }
                    if next < batch.count { try Task.checkCancellation(); add() }
                }
            }
            try await store.save(results, box: box)
            try await featurePrints.flush(); try await embeddings.flush(); try await faceVectors.flush()
            try await store.saveCheckpoint(stage: "analysis", last: batch.last?.0.id, processed: p.analyzed, failed: p.failed)
            Log.signposter.endInterval("analysis-batch", interval)
            p.state = paused ? .paused : .running
            await progress(p)
            start += batchSize
        }
        p.state = .finished
        await progress(p)
    }

    private enum Outcome: Sendable { case done(AnalysisResult, complete: Bool), cloudOnly, failed }

    private nonisolated func analyze(_ asset: AssetInfo, stages: AnalysisStages, options: AnalysisOptions,
                                     classifier: any ImageClassifying, clip: (any ImageTextEmbedding)?, face: (any FaceEmbedding)?) async -> Outcome {
        let needsDetail = !stages.isDisjoint(with: [.ocr, .faces])
        let image: CGImage
        do {
            image = try await repository.image(for: asset.id, options: .init(maxPixel: needsDetail ? 1600 : 640, allowNetwork: options.allowNetwork))
        } catch LuminaError.iCloudOnly { return .cloudOnly }
        catch { return .failed }

        var r = AnalysisResult(asset: asset, completed: [])
        var stages = stages
        if asset.mediaType == .video, stages.contains(.videoContent) {
            await analyzeVideo(asset, stages: stages, options: options, classifier: classifier, clip: clip, into: &r)
        }
        let requested = stages
        if asset.mediaType == .video { stages.subtract([.classification, .ocr, .embedding, .speech, .videoContent]) }
        // Each stage fails independently; a failed stage stays unmarked and is retried on the next run.
        if stages.contains(.classification), let obs = try? await classifier.classify(image) {
            r.tags = CategoryMapper().tags(from: obs); r.completed.insert(.classification)
        }
        if stages.contains(.visualHash), let ph = try? PerceptualHash.pHash(image), let dh = try? PerceptualHash.dHash(image) {
            r.perceptualHash = ph; r.differenceHash = dh; r.completed.insert(.visualHash)
        }
        if stages.contains(.featurePrint), let obs = try? await GenerateImageFeaturePrintRequest().perform(on: image) {
            let vector = obs.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            if (try? await featurePrints.upsert(id: asset.id, vector: vector)) != nil { r.completed.insert(.featurePrint) }
        }
        if stages.contains(.quality), var q = try? QualityAnalyzer.measure(image, originalPixels: asset.pixelCount) {
            q.aesthetics = await QualityAnalyzer.aesthetics(image)
            r.quality = q; r.completed.insert(.quality)
        }
        if stages.contains(.ocr), let t = try? await TextRecognizer.recognize(image) {
            if !t.text.isEmpty {
                r.ocr = t
                if let kind = DocumentClassifier.classify(t.text) {
                    let cat: PhotoCategory = kind == .receipt ? .receipts : .documents
                    r.tags?.append(TagInfo(label: kind.rawValue, confidence: t.confidence, category: cat, isUserAssigned: false))
                }
            }
            r.completed.insert(.ocr)
        }
        if stages.contains(.faces), let found = try? await FaceAnalyzer.detect(in: image) {
            var infos: [FaceInfo] = []
            for f in found {
                let id = UUID()
                var has = false
                if let face, let v = try? await face.embed(face: f.crop) {
                    has = (try? await faceVectors.upsert(id: id.uuidString, vector: v)) != nil
                }
                infos.append(FaceInfo(id: id, photoID: asset.id, box: f.box, confidence: f.confidence, groupID: nil, hasEmbedding: has))
            }
            r.faces = infos; r.completed.insert(.faces)
        }
        if stages.contains(.embedding), let clip, let v = try? await clip.embed(image: image),
           (try? await embeddings.upsert(id: asset.id, vector: v)) != nil {
            r.embeddingDimensions = v.count; r.embeddingModel = clip.modelID; r.completed.insert(.embedding)
        }
        if r.completed.isEmpty { return .failed }
        return .done(r, complete: r.completed.isSuperset(of: requested))
    }

    private nonisolated func analyzeVideo(_ asset: AssetInfo, stages: AnalysisStages, options: AnalysisOptions,
                                          classifier: any ImageClassifying, clip: (any ImageTextEmbedding)?, into r: inout AnalysisResult) async {
        guard let av = try? await repository.videoAsset(for: asset.id, allowNetwork: options.allowNetwork).value,
              let frames = try? await VideoAnalyzer.frames(of: av) else { return }
        r.completed.insert(.videoContent)
        if stages.contains(.classification) {
            var perFrame: [[(label: String, confidence: Double)]] = []
            for f in frames { if let o = try? await classifier.classify(f) { perFrame.append(o) } }
            if !perFrame.isEmpty {
                r.tags = CategoryMapper().tags(from: VideoAnalyzer.merge(perFrame)); r.completed.insert(.classification)
            }
        }
        var parts: [String] = []
        if stages.contains(.ocr) {
            var texts: [String] = [], worked = false
            for f in frames { if let t = try? await TextRecognizer.recognize(f) { texts.append(t.text); worked = true } }
            let merged = VideoAnalyzer.mergeText(texts)
            if !merged.isEmpty { parts.append(merged) }
            if worked { r.completed.insert(.ocr) }
        }
        if stages.contains(.speech), let spoken = try? await VideoAnalyzer.transcript(of: av) {
            if !spoken.isEmpty { parts.append("Spoken words:\n" + spoken) }
            r.completed.insert(.speech)
        }
        if !parts.isEmpty { r.ocr = (parts.joined(separator: "\n\n"), nil, 1) }
        if stages.contains(.embedding), let clip {
            await embeddings.remove(ids: [asset.id])
            var dims: Int?
            for (n, f) in frames.enumerated() {
                guard let v = try? await clip.embed(image: f) else { continue }
                let key = n == 0 ? asset.id : "\(asset.id)#\(n)"
                if (try? await embeddings.upsert(id: key, vector: v)) != nil { dims = v.count }
            }
            if let dims { r.embeddingDimensions = dims; r.embeddingModel = clip.modelID; r.completed.insert(.embedding) }
        }
    }
}
