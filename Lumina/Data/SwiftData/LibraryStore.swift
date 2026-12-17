import Foundation
import SwiftData

struct FaceInfo: Identifiable, Sendable, Hashable {
    let id: UUID
    var photoID: String
    var box: [Double]
    var confidence: Double
    var groupID: UUID?
    var hasEmbedding: Bool
}

struct PersonInfo: Identifiable, Sendable, Hashable {
    let id: UUID
    var name: String
    var coverPhotoID: String?
    var isHidden: Bool
    var faces: [FaceInfo]
}

struct SmartAlbumInfo: Identifiable, Sendable, Hashable {
    let id: UUID
    var title: String
    var rule: AlbumRule
}

/// Result of analyzing one asset, produced off-actor and persisted in batches.
struct AnalysisResult: Sendable {
    var asset: AssetInfo
    var completed: AnalysisStages
    var tags: [TagInfo]?
    var quality: QualityMetrics?
    var perceptualHash: UInt64?
    var differenceHash: UInt64?
    var ocr: (text: String, language: String?, confidence: Double)?
    var faces: [FaceInfo]?
    var embeddingDimensions: Int?
    var embeddingModel: String?
}

@ModelActor
actor LibraryStore {
    static func makeContainer(directory: URL?) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LuminaSchemaV1.self)
        let config: ModelConfiguration
        if let directory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            config = ModelConfiguration(schema: schema, url: directory.appending(path: "lumina.store"), cloudKitDatabase: .none)
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: LuminaMigrationPlan.self, configurations: config)
    }

    private func record(_ assetID: String) throws -> PhotoRecord? {
        var d = FetchDescriptor<PhotoRecord>(predicate: #Predicate { $0.assetIdentifier == assetID })
        d.fetchLimit = 1
        return try modelContext.fetch(d).first
    }

    func loadIndex(box: SecureBox) throws -> [String: IndexedPhoto] {
        var out: [String: IndexedPhoto] = [:]
        var tags: [String: [TagInfo]] = [:]
        for t in try modelContext.fetch(FetchDescriptor<PhotoTag>()) {
            tags[t.photoID, default: []].append(TagInfo(label: t.label, confidence: t.confidence,
                category: t.category.flatMap(PhotoCategory.init(rawValue:)), isUserAssigned: t.isUserAssigned, isRejected: t.isRejected))
        }
        var ocr: [String: (String, String?)] = [:]
        for o in try modelContext.fetch(FetchDescriptor<OCRRecord>()) {
            if let plain = try? box.open(o.recognizedText) { ocr[o.photoID] = (String(decoding: plain, as: UTF8.self), o.language) }
        }
        var people: [String: Set<UUID>] = [:]
        for f in try modelContext.fetch(FetchDescriptor<FaceRecord>()) {
            if let g = f.personGroupID { people[f.photoID, default: []].insert(g) }
        }
        for r in try modelContext.fetch(FetchDescriptor<PhotoRecord>()) {
            let asset = AssetInfo(id: r.assetIdentifier, creationDate: r.creationDate, modificationDate: r.modificationDate,
                                  width: r.width, height: r.height, mediaType: MediaType(rawValue: r.mediaType) ?? .photo,
                                  latitude: r.latitude, longitude: r.longitude, isFavorite: r.isFavorite)
            var p = IndexedPhoto(asset: asset)
            p.tags = tags[r.assetIdentifier] ?? []
            p.quality = r.qualityData.flatMap { try? JSONDecoder().decode(QualityMetrics.self, from: $0) }
            p.qualityScore = r.qualityScore
            p.perceptualHash = r.perceptualHash.map { UInt64(bitPattern: $0) }
            p.differenceHash = r.differenceHash.map { UInt64(bitPattern: $0) }
            p.contentHash = r.contentHash
            p.measuredBytes = r.measuredFileSize
            p.stages = r.modelVersion == AppConfig.pipelineVersion ? AnalysisStages(rawValue: r.analysisStatus) : []
            p.ocrText = ocr[r.assetIdentifier]?.0
            p.ocrLanguage = ocr[r.assetIdentifier]?.1
            p.personGroupIDs = people[r.assetIdentifier] ?? []
            p.locationName = r.locationName
            p.recommendationDismissed = r.recommendationDismissed
            out[r.assetIdentifier] = p
        }
        return out
    }

    func save(_ results: [AnalysisResult], box: SecureBox) throws {
        for res in results {
            let id = res.asset.id
            let r: PhotoRecord
            if let existing = try record(id) {
                r = existing
                let edited = abs(r.modificationDate.timeIntervalSince(res.asset.modificationDate)) > 1
                if edited || r.modelVersion != AppConfig.pipelineVersion {
                    r.analysisStatus = 0
                    r.contentHash = nil
                    r.measuredFileSize = nil
                }
            } else {
                r = PhotoRecord(asset: res.asset)
                modelContext.insert(r)
            }
            r.modificationDate = res.asset.modificationDate
            r.width = res.asset.width; r.height = res.asset.height
            r.isFavorite = res.asset.isFavorite
            r.modelVersion = AppConfig.pipelineVersion
            r.analysisStatus |= res.completed.rawValue
            r.analyzedAt = .now
            if let q = res.quality { r.qualityScore = q.score; r.qualityData = try JSONEncoder().encode(q) }
            if let h = res.perceptualHash { r.perceptualHash = Int64(bitPattern: h) }
            if let h = res.differenceHash { r.differenceHash = Int64(bitPattern: h) }
            if let tags = res.tags {
                // User corrections survive reindexing; only model output is replaced.
                for old in r.tags where !old.isUserAssigned && !old.isRejected { modelContext.delete(old) }
                for t in tags {
                    let m = PhotoTag(photoID: id, info: t)
                    modelContext.insert(m); m.photo = r
                }
            }
            if let o = res.ocr {
                for old in r.ocr { modelContext.delete(old) }
                let m = OCRRecord(photoID: id, recognizedText: try box.seal(Data(o.text.utf8)), language: o.language, confidence: o.confidence)
                modelContext.insert(m); m.photo = r
            }
            if let faces = res.faces {
                for old in r.faces { modelContext.delete(old) }
                for f in faces {
                    let m = FaceRecord(id: f.id, photoID: id, boundingBox: f.box, embeddingReference: f.hasEmbedding ? f.id.uuidString : "", confidence: f.confidence)
                    modelContext.insert(m); m.photo = r
                }
            }
            if let dims = res.embeddingDimensions, let model = res.embeddingModel {
                for old in r.embeddings { modelContext.delete(old) }
                let m = PhotoEmbedding(photoID: id, vectorReference: id, dimensions: dims, modelVersion: model)
                modelContext.insert(m); m.photo = r
            }
        }
        try modelContext.save()
    }

    func remove(assetIDs: [String]) throws {
        for id in assetIDs { if let r = try record(id) { modelContext.delete(r) } }
        try modelContext.save()
    }

    func setContentHashes(_ hashes: [String: String]) throws {
        for (id, h) in hashes { try record(id)?.contentHash = h }
        try modelContext.save()
    }
    func setMeasuredBytes(_ sizes: [String: Int64]) throws {
        for (id, s) in sizes { try record(id)?.measuredFileSize = s }
        try modelContext.save()
    }
    func setLocationNames(_ names: [String: String]) throws {
        for (id, n) in names { try record(id)?.locationName = n }
        try modelContext.save()
    }
    func dismissRecommendation(_ id: String) throws {
        try record(id)?.recommendationDismissed = true
        try modelContext.save()
    }

    func setUserCategory(_ category: PhotoCategory, applies: Bool, asset: AssetInfo) throws {
        let r: PhotoRecord
        if let e = try record(asset.id) { r = e } else {
            r = PhotoRecord(asset: asset); r.modelVersion = AppConfig.pipelineVersion; modelContext.insert(r)
        }
        for t in r.tags where t.category == category.rawValue && (t.isUserAssigned || t.isRejected) { modelContext.delete(t) }
        let t = PhotoTag(photoID: asset.id, info: TagInfo(label: category.rawValue, confidence: 1, category: category, isUserAssigned: applies, isRejected: !applies))
        modelContext.insert(t); t.photo = r
        try modelContext.save()
    }

    // MARK: Checkpoints
    func saveCheckpoint(stage: String, last: String?, processed: Int, failed: Int) throws {
        var d = FetchDescriptor<AnalysisCheckpoint>(predicate: #Predicate { $0.processingStage == stage })
        d.fetchLimit = 1
        if let c = try modelContext.fetch(d).first {
            c.lastProcessedIdentifier = last; c.processedCount = processed; c.failedCount = failed; c.updatedAt = .now
        } else {
            modelContext.insert(AnalysisCheckpoint(processingStage: stage, lastProcessedIdentifier: last, processedCount: processed, failedCount: failed))
        }
        try modelContext.save()
    }
    func checkpoint(stage: String) throws -> (last: String?, processed: Int, failed: Int)? {
        let d = FetchDescriptor<AnalysisCheckpoint>(predicate: #Predicate { $0.processingStage == stage })
        return try modelContext.fetch(d).first.map { ($0.lastProcessedIdentifier, $0.processedCount, $0.failedCount) }
    }

    // MARK: Duplicate review decisions
    func dismissedSignatures() throws -> Set<String> {
        Set(try modelContext.fetch(FetchDescriptor<DuplicateGroup>()).filter { $0.reviewStatus != "pending" }.map(\.signature))
    }
    func recordDecision(_ group: DuplicateSet, status: String) throws {
        let g = DuplicateGroup(groupType: group.kind.rawValue, signature: group.signature, recommendedAssetID: group.recommendedID, estimatedSavings: group.savings, reviewStatus: status)
        modelContext.insert(g)
        for m in group.members {
            let dm = DuplicateMember(groupID: g.id, photoID: m.id, similarityScore: m.similarity)
            modelContext.insert(dm); dm.group = g
        }
        try modelContext.save()
    }

    // MARK: Smart albums
    func smartAlbums() throws -> [SmartAlbumInfo] {
        try modelContext.fetch(FetchDescriptor<SmartAlbum>(sortBy: [SortDescriptor(\.createdAt)])).compactMap { a in
            (try? JSONDecoder().decode(AlbumRule.self, from: a.rules)).map { SmartAlbumInfo(id: a.id, title: a.title, rule: $0) }
        }
    }
    func upsertAlbum(_ info: SmartAlbumInfo) throws {
        let id = info.id
        let data = try JSONEncoder().encode(info.rule)
        if let a = try modelContext.fetch(FetchDescriptor<SmartAlbum>(predicate: #Predicate { $0.id == id })).first {
            a.title = info.title; a.rules = data; a.updatedAt = .now
        } else {
            modelContext.insert(SmartAlbum(id: id, title: info.title, rules: data))
        }
        try modelContext.save()
    }
    func deleteAlbum(_ id: UUID) throws {
        try modelContext.delete(model: SmartAlbum.self, where: #Predicate { $0.id == id })
        try modelContext.save()
    }

    // MARK: Memories
    func memories() throws -> [MemoryInfo] {
        try modelContext.fetch(FetchDescriptor<MemoryCollection>(sortBy: [SortDescriptor(\.startDate, order: .reverse)])).map {
            MemoryInfo(id: $0.id, title: $0.title, summary: $0.summary, assetIDs: $0.assetIdentifiers, start: $0.startDate, end: $0.endDate, locationName: $0.locationName)
        }
    }
    func saveMemory(_ m: MemoryInfo) throws {
        modelContext.insert(MemoryCollection(id: m.id, title: m.title, summary: m.summary, assetIdentifiers: m.assetIDs, startDate: m.start, endDate: m.end, locationName: m.locationName))
        try modelContext.save()
    }
    func deleteMemory(_ id: UUID) throws {
        try modelContext.delete(model: MemoryCollection.self, where: #Predicate { $0.id == id })
        try modelContext.save()
    }

    // MARK: People
    func people() throws -> [PersonInfo] {
        var faces: [UUID: [FaceInfo]] = [:]
        for f in try modelContext.fetch(FetchDescriptor<FaceRecord>()) {
            guard let g = f.personGroupID else { continue }
            faces[g, default: []].append(FaceInfo(id: f.id, photoID: f.photoID, box: f.boundingBox, confidence: f.confidence, groupID: g, hasEmbedding: !f.embeddingReference.isEmpty))
        }
        return try modelContext.fetch(FetchDescriptor<PersonGroup>(sortBy: [SortDescriptor(\.createdAt)])).compactMap { g in
            guard let fs = faces[g.id], !fs.isEmpty else { return nil }
            return PersonInfo(id: g.id, name: g.displayName, coverPhotoID: g.coverPhotoID ?? fs.first?.photoID, isHidden: g.isHidden, faces: fs)
        }
    }
    func faceCount() throws -> Int { try modelContext.fetchCount(FetchDescriptor<FaceRecord>()) }
    func ungroupedFaces() throws -> [FaceInfo] {
        try modelContext.fetch(FetchDescriptor<FaceRecord>(predicate: #Predicate { $0.personGroupID == nil && $0.embeddingReference != "" })).map {
            FaceInfo(id: $0.id, photoID: $0.photoID, box: $0.boundingBox, confidence: $0.confidence, groupID: nil, hasEmbedding: true)
        }
    }
    func assign(faceIDs: [UUID], to groupID: UUID?) throws {
        let set = Set(faceIDs)
        for f in try modelContext.fetch(FetchDescriptor<FaceRecord>()) where set.contains(f.id) {
            f.personGroupID = groupID
            // A removed match must not be silently re-clustered.
            if groupID == nil { f.embeddingReference = "" }
        }
        try modelContext.save()
    }
    func createGroup(name: String, faceIDs: [UUID]) throws {
        let g = PersonGroup(displayName: name, coverPhotoID: nil)
        modelContext.insert(g)
        try assign(faceIDs: faceIDs, to: g.id)
    }
    func updateGroup(_ id: UUID, name: String? = nil, hidden: Bool? = nil) throws {
        guard let g = try modelContext.fetch(FetchDescriptor<PersonGroup>(predicate: #Predicate { $0.id == id })).first else { return }
        if let name { g.displayName = name }
        if let hidden { g.isHidden = hidden }
        try modelContext.save()
    }
    func merge(_ source: UUID, into target: UUID) throws {
        for f in try modelContext.fetch(FetchDescriptor<FaceRecord>()) where f.personGroupID == source { f.personGroupID = target }
        try modelContext.delete(model: PersonGroup.self, where: #Predicate { $0.id == source })
        try modelContext.save()
    }

    // MARK: Erasure
    private func clearStage(_ stage: AnalysisStages) throws {
        for r in try modelContext.fetch(FetchDescriptor<PhotoRecord>()) { r.analysisStatus &= ~stage.rawValue }
    }
    func deleteFaceData() throws {
        for f in try modelContext.fetch(FetchDescriptor<FaceRecord>()) { modelContext.delete(f) }
        for g in try modelContext.fetch(FetchDescriptor<PersonGroup>()) { modelContext.delete(g) }
        try clearStage(.faces)
        try modelContext.save()
    }
    func deleteOCRData() throws {
        for o in try modelContext.fetch(FetchDescriptor<OCRRecord>()) { modelContext.delete(o) }
        try clearStage(.ocr)
        try clearStage(.speech)
        try clearStage(.videoContent)
        try modelContext.save()
    }
    func invalidateEmbeddings() throws {
        for e in try modelContext.fetch(FetchDescriptor<PhotoEmbedding>()) { modelContext.delete(e) }
        try clearStage(.embedding)
        try modelContext.save()
    }
    func deleteAllAnalysis() throws {
        for r in try modelContext.fetch(FetchDescriptor<PhotoRecord>()) { modelContext.delete(r) }
        for g in try modelContext.fetch(FetchDescriptor<PersonGroup>()) { modelContext.delete(g) }
        for g in try modelContext.fetch(FetchDescriptor<DuplicateGroup>()) { modelContext.delete(g) }
        for c in try modelContext.fetch(FetchDescriptor<AnalysisCheckpoint>()) { modelContext.delete(c) }
        try modelContext.save()
    }
    func resetEverything() throws {
        try deleteAllAnalysis()
        for a in try modelContext.fetch(FetchDescriptor<SmartAlbum>()) { modelContext.delete(a) }
        for m in try modelContext.fetch(FetchDescriptor<MemoryCollection>()) { modelContext.delete(m) }
        for p in try modelContext.fetch(FetchDescriptor<UserPreferences>()) { modelContext.delete(p) }
        try modelContext.save()
    }
}
