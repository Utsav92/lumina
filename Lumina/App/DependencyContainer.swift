import Foundation
import SwiftData

/// Composition root. Everything below the UI is constructed here and injected.
struct DependencyContainer: Sendable {
    let config: AppConfig
    let repository: any PhotoLibraryRepository
    let photos: PhotoLibraryService
    let store: LibraryStore
    let box: SecureBox
    let featurePrints: VectorStore
    let embeddings: VectorStore
    let faceVectors: VectorStore
    let indexer: IndexingService
    let locations: LocationService
    let models: ModelManager
    let captures: CaptureStore

    static func make(config: AppConfig = .current, repository: (any PhotoLibraryRepository)? = nil, inMemory: Bool = false) throws -> DependencyContainer {
        let root = config.rootDirectory
        if config.isUITesting {
            try? FileManager.default.removeItem(at: root)
            UserDefaults().removePersistentDomain(forName: "app.lumina.photos.demo")
        }
        let ephemeral = inMemory || config.isDemo
        let box = try ephemeral ? SecureBox.ephemeral() : SecureBox.fromKeychain()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Demo and test stores are in memory: nothing synthetic is ever persisted.
        let store = LibraryStore(modelContainer: try LibraryStore.makeContainer(directory: ephemeral ? nil : root))
        func vectors(_ name: String, sealed: Bool = false) -> VectorStore {
            VectorStore(url: ephemeral ? nil : root.appending(path: name), box: sealed ? box : nil)
        }
        let captures = CaptureStore(directory: root.appending(path: "Captures", directoryHint: .isDirectory))
        let repo = repository ?? CombinedPhotoRepository(base: config.isDemo ? DemoPhotoRepository() : PhotoKitRepository(), captures: captures)
        let fp = vectors("feature-prints.bin"), emb = vectors("embeddings.bin"), faces = vectors("faces.bin", sealed: true)
        return DependencyContainer(config: config, repository: repo, photos: PhotoLibraryService(repository: repo), store: store, box: box,
                                   featurePrints: fp, embeddings: emb, faceVectors: faces,
                                   indexer: IndexingService(repository: repo, store: store, box: box, featurePrints: fp, embeddings: emb, faceVectors: faces),
                                   locations: LocationService(directory: root), models: ModelManager(root: root), captures: captures)
    }
}
