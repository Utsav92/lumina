import Foundation
import CoreML
import CoreImage
import CoreGraphics

protocol ImageTextEmbedding: Sendable {
    var modelID: String { get }
    func embed(image: CGImage) async throws -> [Float]
    func embed(text: String) async throws -> [Float]
}
protocol FaceEmbedding: Sendable {
    var modelID: String { get }
    func embed(face: CGImage) async throws -> [Float]
}

enum CoreMLSupport {
    static func pixelBuffer(from image: CGImage, side: Int) throws -> CVPixelBuffer {
        var out: CVPixelBuffer?
        let attrs = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        guard CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, attrs, &out) == kCVReturnSuccess, let buf = out else { throw LuminaError.imageDecodeFailed }
        CVPixelBufferLockBaseAddress(buf, [])
        defer { CVPixelBufferUnlockBaseAddress(buf, []) }
        guard let c = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: side, height: side, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buf),
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { throw LuminaError.imageDecodeFailed }
        c.interpolationQuality = .high
        let s = Double(side) / Double(min(image.width, image.height))
        let w = Double(image.width) * s, h = Double(image.height) * s
        c.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        return buf
    }

    static func floats(_ a: MLMultiArray) -> [Float] {
        MLShapedArray<Float>(converting: a).scalars
    }

    /// Synchronous on purpose: keeps the model inside the calling actor.
    static func predict(_ model: MLModel, _ input: MLFeatureProvider) throws -> [Float] {
        try output(model.prediction(from: input))
    }

    static func output(_ p: MLFeatureProvider) throws -> [Float] {
        guard let a = p.featureValue(for: "embedding")?.multiArrayValue else { throw LuminaError.modelInvalid("missing output named “embedding”") }
        return floats(a)
    }
}

/// CLIP-style dual encoder loaded from a model directory containing
/// ImageEncoder.mlmodelc, TextEncoder.mlmodelc, vocab.json, merges.txt. See MODELS.md.
actor CoreMLCLIP: ImageTextEmbedding {
    nonisolated let modelID: String
    private let imageModel: MLModel
    private let textModel: MLModel
    private let tokenizer: CLIPTokenizer

    init(directory: URL) throws {
        imageModel = try MLModel(contentsOf: directory.appending(path: "ImageEncoder.mlmodelc"))
        textModel = try MLModel(contentsOf: directory.appending(path: "TextEncoder.mlmodelc"))
        tokenizer = try CLIPTokenizer(vocabURL: directory.appending(path: "vocab.json"), mergesURL: directory.appending(path: "merges.txt"))
        // Both encoders must declare the same family, or similarities are meaningless.
        func family(_ m: MLModel) -> String? { (m.modelDescription.metadata[.creatorDefinedKey] as? [String: String])?["lumina.family"] }
        guard let a = family(imageModel), let b = family(textModel), a == b else { throw LuminaError.modelInvalid("image and text encoders don't declare the same lumina.family") }
        modelID = a
    }

    func embed(image: CGImage) async throws -> [Float] {
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: CoreMLSupport.pixelBuffer(from: image, side: 224))])
        return try CoreMLSupport.predict(imageModel, input)
    }

    func embed(text: String) async throws -> [Float] {
        let ids = tokenizer.encode(text)
        let arr = try MLMultiArray(shape: [1, 77], dataType: .int32)
        for (i, id) in ids.enumerated() { arr[i] = NSNumber(value: id) }
        return try CoreMLSupport.predict(textModel, MLDictionaryFeatureProvider(dictionary: ["tokens": MLFeatureValue(multiArray: arr)]))
    }
}

/// Face embedder loaded from FaceEmbedder.mlmodelc (112×112 image in, “embedding” out). See MODELS.md.
actor CoreMLFaceEmbedder: FaceEmbedding {
    nonisolated let modelID = "face-embedder"
    private let model: MLModel
    init(url: URL) throws { model = try MLModel(contentsOf: url) }
    func embed(face: CGImage) async throws -> [Float] {
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: CoreMLSupport.pixelBuffer(from: face, side: 112))])
        return try CoreMLSupport.predict(model, input)
    }
}

/// Finds and installs user-supplied models in Application Support.
struct ModelManager: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case clip = "CLIP", face = "Face", classifier = "Classifier"
    }
    let root: URL

    func directory(_ kind: Kind) -> URL { root.appending(path: "Models/\(kind.rawValue)", directoryHint: .isDirectory) }

    func loadCLIP() -> (any ImageTextEmbedding)? { try? CoreMLCLIP(directory: directory(.clip)) }
    func loadFace() -> (any FaceEmbedding)? { try? CoreMLFaceEmbedder(url: directory(.face).appending(path: "FaceEmbedder.mlmodelc")) }
    func loadClassifier() -> (any ImageClassifying)? { try? CoreMLClassifier(compiledModelURL: directory(.classifier).appending(path: "Classifier.mlmodelc")) }

    /// Installs from a user-picked folder (CLIP) or a single .mlpackage/.mlmodel (face, classifier).
    func install(_ kind: Kind, from source: URL) async throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let staging = URL.temporaryDirectory.appending(path: "lumina-model-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        func compile(_ from: URL, as name: String) async throws {
            let compiled = from.pathExtension == "mlmodelc" ? from : try await MLModel.compileModel(at: from)
            try fm.copyItem(at: compiled, to: staging.appending(path: "\(name).mlmodelc"))
        }
        switch kind {
        case .clip:
            for name in ["ImageEncoder", "TextEncoder"] {
                let pkg = source.appending(path: "\(name).mlpackage"), comp = source.appending(path: "\(name).mlmodelc")
                guard let found = [pkg, comp].first(where: { fm.fileExists(atPath: $0.path) }) else { throw LuminaError.modelInvalid("the folder has no \(name).mlpackage") }
                try await compile(found, as: name)
            }
            for f in ["vocab.json", "merges.txt"] {
                guard fm.fileExists(atPath: source.appending(path: f).path) else { throw LuminaError.modelInvalid("the folder has no \(f)") }
                try fm.copyItem(at: source.appending(path: f), to: staging.appending(path: f))
            }
            _ = try CoreMLCLIP(directory: staging)
        case .face:
            try await compile(source, as: "FaceEmbedder")
            _ = try CoreMLFaceEmbedder(url: staging.appending(path: "FaceEmbedder.mlmodelc"))
        case .classifier:
            try await compile(source, as: "Classifier")
            _ = try CoreMLClassifier(compiledModelURL: staging.appending(path: "Classifier.mlmodelc"))
        }
        let dest = directory(kind)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: staging, to: dest)
    }

    func remove(_ kind: Kind) throws {
        let d = directory(kind)
        if FileManager.default.fileExists(atPath: d.path) { try FileManager.default.removeItem(at: d) }
    }
}
