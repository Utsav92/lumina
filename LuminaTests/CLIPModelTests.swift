import Testing
import Foundation
import CoreGraphics
@testable import Lumina

private let clipDir = ProcessInfo.processInfo.environment["LUMINA_CLIP_DIR"]

/// Runs against a real converted model. Opt-in: TEST_RUNNER_LUMINA_CLIP_DIR=/path, iOS simulator destination.
@Suite(.enabled(if: clipDir != nil)) struct CLIPModelTests {
    func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(red: r, green: g, blue: b, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        return try #require(c.makeImage())
    }

    @Test func tokenizerMatchesOpenAI() throws {
        let dir = URL(filePath: try #require(clipDir))
        let t = try CLIPTokenizer(vocabURL: dir.appending(path: "vocab.json"), mergesURL: dir.appending(path: "merges.txt"))
        #expect(Array(t.encode("a photo of a cat").prefix(7)) == [49406, 320, 1125, 539, 320, 2368, 49407])
    }

    @Test func installsAndMatchesTextToImages() async throws {
        let root = URL.temporaryDirectory.appending(path: "clip-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = ModelManager(root: root)
        try await manager.install(.clip, from: URL(filePath: try #require(clipDir)))
        let clip = try #require(manager.loadCLIP())
        let store = VectorStore(url: nil)
        try await store.upsert(id: "red", vector: try await clip.embed(image: solid(0.95, 0.05, 0.05)))
        try await store.upsert(id: "blue", vector: try await clip.embed(image: solid(0.05, 0.1, 0.95)))
        try await store.upsert(id: "green", vector: try await clip.embed(image: solid(0.05, 0.85, 0.1)))
        #expect(await store.dimensions == 512)
        for color in ["red", "blue", "green"] {
            let hits = await store.search(try await clip.embed(text: "a solid \(color) image"), k: 3)
            #expect(hits.first?.id == color, "\(color): \(hits)")
        }
    }
}

private let facePath = ProcessInfo.processInfo.environment["LUMINA_FACE_MODEL"]

/// Opt-in: TEST_RUNNER_LUMINA_FACE_MODEL=/path/to/FaceEmbedder.mlpackage
@Suite(.enabled(if: facePath != nil)) struct FaceModelTests {
    @Test func installsAndEmbeds() async throws {
        let root = URL.temporaryDirectory.appending(path: "face-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = ModelManager(root: root)
        try await manager.install(.face, from: URL(filePath: try #require(facePath)))
        let model = try #require(manager.loadFace())
        let v = try await model.embed(face: DemoPhotoRepository.draw(width: 160, height: 160, seed: 5))
        #expect(v.count == 128)
        let finite = v.allSatisfy { $0.isFinite }
        #expect(finite)
    }
}
