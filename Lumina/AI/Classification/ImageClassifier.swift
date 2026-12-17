import Foundation
import Vision
import CoreML
import CoreGraphics

/// Implement this to plug an improved classifier into the pipeline.
protocol ImageClassifying: Sendable {
    var modelVersion: String { get }
    func classify(_ image: CGImage) async throws -> [(label: String, confidence: Double)]
}

struct VisionClassifier: ImageClassifying {
    let modelVersion = "vision-classify"
    func classify(_ image: CGImage) async throws -> [(label: String, confidence: Double)] {
        let obs = try await ClassifyImageRequest().perform(on: image)
        return obs.filter { $0.confidence >= 0.1 }.prefix(30).map { ($0.identifier, Double($0.confidence)) }
    }
}

/// Any compiled Core ML image classifier that Vision can drive (labels + probabilities).
struct CoreMLClassifier: ImageClassifying {
    let modelVersion: String
    private let model: SendableBox<VNCoreMLModel>
    init(compiledModelURL: URL) throws {
        model = SendableBox(try VNCoreMLModel(for: MLModel(contentsOf: compiledModelURL)))
        modelVersion = compiledModelURL.deletingPathExtension().lastPathComponent
    }
    func classify(_ image: CGImage) async throws -> [(label: String, confidence: Double)] {
        let request = VNCoreMLRequest(model: model.value)
        request.imageCropAndScaleOption = .centerCrop
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let results = request.results as? [VNClassificationObservation] else { throw LuminaError.modelInvalid("it doesn't output class labels") }
        return results.prefix(30).map { ($0.identifier, Double($0.confidence)) }
    }
}
