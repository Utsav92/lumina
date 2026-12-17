import Foundation
import SwiftData

enum LuminaSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [PhotoRecord.self, PhotoTag.self, PhotoEmbedding.self, FaceRecord.self, PersonGroup.self,
         OCRRecord.self, DuplicateGroup.self, DuplicateMember.self, SmartAlbum.self,
         MemoryCollection.self, AnalysisCheckpoint.self, UserPreferences.self]
    }

    @Model final class PhotoRecord {
        #Unique<PhotoRecord>([\.assetIdentifier])
        #Index<PhotoRecord>([\.assetIdentifier], [\.creationDate])
        var id: UUID = UUID()
        /// PhotoKit localIdentifier. Device-local: never synced.
        var assetIdentifier: String
        var creationDate: Date
        var modificationDate: Date
        var width: Int
        var height: Int
        var mediaType: String
        var latitude: Double?
        var longitude: Double?
        var estimatedFileSize: Int64
        var measuredFileSize: Int64?
        var isFavorite: Bool
        var qualityScore: Double?
        var qualityData: Data?
        var perceptualHash: Int64?
        var differenceHash: Int64?
        var contentHash: String?
        var analysisStatus: Int
        var analyzedAt: Date?
        var modelVersion: String
        var locationName: String?
        var recommendationDismissed: Bool = false
        @Relationship(deleteRule: .cascade, inverse: \PhotoTag.photo) var tags: [PhotoTag] = []
        @Relationship(deleteRule: .cascade, inverse: \PhotoEmbedding.photo) var embeddings: [PhotoEmbedding] = []
        @Relationship(deleteRule: .cascade, inverse: \FaceRecord.photo) var faces: [FaceRecord] = []
        @Relationship(deleteRule: .cascade, inverse: \OCRRecord.photo) var ocr: [OCRRecord] = []

        init(asset: AssetInfo) {
            assetIdentifier = asset.id
            creationDate = asset.creationDate
            modificationDate = asset.modificationDate
            width = asset.width
            height = asset.height
            mediaType = asset.mediaType.rawValue
            latitude = asset.latitude
            longitude = asset.longitude
            estimatedFileSize = asset.estimatedBytes
            isFavorite = asset.isFavorite
            analysisStatus = 0
            modelVersion = ""
        }
    }

    @Model final class PhotoTag {
        var id: UUID = UUID()
        var photoID: String
        var label: String
        var confidence: Double
        var category: String?
        var isUserAssigned: Bool
        var isRejected: Bool
        var photo: PhotoRecord?
        init(photoID: String, info: TagInfo) {
            self.photoID = photoID; label = info.label; confidence = info.confidence
            category = info.category?.rawValue; isUserAssigned = info.isUserAssigned; isRejected = info.isRejected
        }
    }

    @Model final class PhotoEmbedding {
        var id: UUID = UUID()
        var photoID: String
        var vectorReference: String
        var dimensions: Int
        var modelVersion: String
        var photo: PhotoRecord?
        init(photoID: String, vectorReference: String, dimensions: Int, modelVersion: String) {
            self.photoID = photoID; self.vectorReference = vectorReference
            self.dimensions = dimensions; self.modelVersion = modelVersion
        }
    }

    @Model final class FaceRecord {
        var id: UUID = UUID()
        var photoID: String
        /// Normalized x, y, width, height (origin bottom-left, as Vision reports it).
        var boundingBox: [Double]
        var embeddingReference: String
        var personGroupID: UUID?
        var confidence: Double
        var photo: PhotoRecord?
        init(id: UUID, photoID: String, boundingBox: [Double], embeddingReference: String, confidence: Double) {
            self.id = id; self.photoID = photoID; self.boundingBox = boundingBox
            self.embeddingReference = embeddingReference; self.confidence = confidence
        }
    }

    @Model final class PersonGroup {
        #Unique<PersonGroup>([\.id])
        var id: UUID
        var displayName: String
        var coverPhotoID: String?
        var createdAt: Date
        var isHidden: Bool
        init(id: UUID = UUID(), displayName: String, coverPhotoID: String?) {
            self.id = id; self.displayName = displayName; self.coverPhotoID = coverPhotoID
            createdAt = .now; isHidden = false
        }
    }

    @Model final class OCRRecord {
        var id: UUID = UUID()
        var photoID: String
        /// AES-GCM sealed UTF-8. Plaintext is never written to disk.
        var recognizedText: Data
        var language: String?
        var confidence: Double
        var photo: PhotoRecord?
        init(photoID: String, recognizedText: Data, language: String?, confidence: Double) {
            self.photoID = photoID; self.recognizedText = recognizedText
            self.language = language; self.confidence = confidence
        }
    }

    @Model final class DuplicateGroup {
        var id: UUID = UUID()
        var groupType: String
        /// Stable signature of the member set, so review decisions survive rescans.
        var signature: String
        var recommendedAssetID: String
        var estimatedSavings: Int64
        var reviewStatus: String
        @Relationship(deleteRule: .cascade, inverse: \DuplicateMember.group) var members: [DuplicateMember] = []
        init(groupType: String, signature: String, recommendedAssetID: String, estimatedSavings: Int64, reviewStatus: String) {
            self.groupType = groupType; self.signature = signature
            self.recommendedAssetID = recommendedAssetID; self.estimatedSavings = estimatedSavings; self.reviewStatus = reviewStatus
        }
    }

    @Model final class DuplicateMember {
        var id: UUID = UUID()
        var groupID: UUID
        var photoID: String
        var similarityScore: Double
        var group: DuplicateGroup?
        init(groupID: UUID, photoID: String, similarityScore: Double) {
            self.groupID = groupID; self.photoID = photoID; self.similarityScore = similarityScore
        }
    }

    @Model final class SmartAlbum {
        #Unique<SmartAlbum>([\.id])
        var id: UUID
        var title: String
        var coverPhotoID: String?
        var rules: Data
        var createdAt: Date
        var updatedAt: Date
        init(id: UUID = UUID(), title: String, rules: Data) {
            self.id = id; self.title = title; self.rules = rules; createdAt = .now; updatedAt = .now
        }
    }

    @Model final class MemoryCollection {
        #Unique<MemoryCollection>([\.id])
        var id: UUID
        var title: String
        var summary: String
        var assetIdentifiers: [String]
        var startDate: Date
        var endDate: Date
        var locationName: String?
        init(id: UUID, title: String, summary: String, assetIdentifiers: [String], startDate: Date, endDate: Date, locationName: String?) {
            self.id = id; self.title = title; self.summary = summary; self.assetIdentifiers = assetIdentifiers
            self.startDate = startDate; self.endDate = endDate; self.locationName = locationName
        }
    }

    @Model final class AnalysisCheckpoint {
        #Unique<AnalysisCheckpoint>([\.processingStage])
        var id: UUID = UUID()
        var processingStage: String
        var lastProcessedIdentifier: String?
        var processedCount: Int
        var failedCount: Int
        var updatedAt: Date
        init(processingStage: String, lastProcessedIdentifier: String?, processedCount: Int, failedCount: Int) {
            self.processingStage = processingStage; self.lastProcessedIdentifier = lastProcessedIdentifier
            self.processedCount = processedCount; self.failedCount = failedCount; updatedAt = .now
        }
    }

    @Model final class UserPreferences {
        var id: UUID = UUID()
        var scanningEnabled: Bool = true
        var faceGroupingEnabled: Bool = false
        var ocrEnabled: Bool = true
        var backgroundProcessingEnabled: Bool = true
        var cloudSyncEnabled: Bool = false
        var appearance: String = "system"
        var confidenceThreshold: Double = 0.3
        init() {}
    }
}

typealias PhotoRecord = LuminaSchemaV1.PhotoRecord
typealias PhotoTag = LuminaSchemaV1.PhotoTag
typealias PhotoEmbedding = LuminaSchemaV1.PhotoEmbedding
typealias FaceRecord = LuminaSchemaV1.FaceRecord
typealias PersonGroup = LuminaSchemaV1.PersonGroup
typealias OCRRecord = LuminaSchemaV1.OCRRecord
typealias DuplicateGroup = LuminaSchemaV1.DuplicateGroup
typealias DuplicateMember = LuminaSchemaV1.DuplicateMember
typealias SmartAlbum = LuminaSchemaV1.SmartAlbum
typealias MemoryCollection = LuminaSchemaV1.MemoryCollection
typealias AnalysisCheckpoint = LuminaSchemaV1.AnalysisCheckpoint
typealias UserPreferences = LuminaSchemaV1.UserPreferences
