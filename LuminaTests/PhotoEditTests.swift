import Testing
import Foundation
import CoreGraphics
@testable import Lumina

@Suite struct PhotoEditTests {
    let source = try! DemoPhotoRepository.draw(width: 400, height: 200, seed: 3)

    func render(_ change: (inout PhotoEdit) -> Void, mask: CGImage? = nil, faces: [CGRect] = []) throws -> CGImage {
        var e = PhotoEdit(); change(&e)
        return try PhotoEditRenderer.render(source, edit: e, mask: mask, faces: faces)
    }
    func pixels(_ image: CGImage) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: image.width * image.height * 4)
        px.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return px
    }

    @Test(arguments: PhotoEdit.Adjustment.allCases) func everySliderChangesThePhoto(_ a: PhotoEdit.Adjustment) throws {
        let out = try render { $0.values[a] = a.range.upperBound * 0.8 }
        #expect(out.width == 400 && out.height == 200)
        #expect(pixels(out) != pixels(try render { _ in }))
    }
    @Test(arguments: PhotoEdit.Look.allCases.filter { $0 != .original }) func everyFilterChangesThePhoto(_ l: PhotoEdit.Look) throws {
        #expect(pixels(try render { $0.look = l }) != pixels(try render { _ in }))
    }
    /// Asymmetric, detailed and colourful, so no effect can pass through it unchanged by accident.
    var textured: CGImage {
        let w = 400, h = 200
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            px[i] = UInt8(x * 255 / w); px[i + 1] = UInt8((y * y / 3 + x * 3) % 256); px[i + 2] = (x / 23 + y / 17) % 2 == 0 ? 40 : 210
        } }
        return px.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        }
    }
    @Test(arguments: PhotoEffect.allCases) func everyEffectChangesThePhoto(_ fx: PhotoEffect) throws {
        var e = PhotoEdit(); e.effects = [.init(effect: fx, amount: 1)]
        let src = textured
        let out = try PhotoEditRenderer.render(src, edit: e, mask: nil, faces: [])
        #expect(out.width == 400 && out.height == 200)
        #expect(pixels(out) != pixels(try PhotoEditRenderer.render(src, edit: PhotoEdit(), mask: nil, faces: [])))
    }
    @Test func effectsStackAndZeroStrengthDoesNothing() throws {
        let src = textured
        func out(_ fx: [PhotoEdit.AppliedEffect]) throws -> [UInt8] {
            var e = PhotoEdit(); e.effects = fx
            return pixels(try PhotoEditRenderer.render(src, edit: e, mask: nil, faces: []))
        }
        #expect(try out([.init(effect: .invert, amount: 0)]) == out([]))
        #expect(try out([.init(effect: .invert, amount: 1), .init(effect: .halftone, amount: 1)]) != out([.init(effect: .invert, amount: 1)]))
    }
    @Test func rotateSwapsDimensions() throws {
        let out = try render { $0.quarterTurns = 1 }
        #expect(out.width == 200 && out.height == 400)
    }
    @Test func cropKeepsTheRequestedArea() throws {
        let out = try render { $0.crop = CGRect(x: 0.25, y: 0, width: 0.5, height: 0.5) }
        #expect(out.width == 200 && out.height == 100)
    }
    @Test func flipAndStraightenKeepSize() throws {
        let f = try render { $0.flipped = true }, s = try render { $0.straighten = 12 }
        #expect(f.width == 400 && s.width == 400 && s.height == 200)
        #expect(pixels(f) != pixels(try render { _ in }))
    }
    @Test func drawingAndTextAreBurnedIn() throws {
        let plain = pixels(try render { _ in })
        #expect(pixels(try render { $0.strokes = [.init(points: [.init(x: 0.1, y: 0.5), .init(x: 0.9, y: 0.5)], ink: .init(r: 1, g: 0, b: 0), width: 0.05)] }) != plain)
        #expect(pixels(try render { $0.labels = [.init(text: "HELLO", position: .init(x: 0.5, y: 0.5), size: 0.15, ink: .init(r: 1, g: 1, b: 1))] }) != plain)
    }
    @Test func hideFacesOnlyTouchesTheFace() throws {
        let plain = pixels(try render { _ in })
        let out = pixels(try render({ $0.hideFaces = true }, faces: [CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)]))
        #expect(out != plain)
        #expect(Array(out.prefix(400)) == Array(plain.prefix(400)))
    }
    @Test func removingTheBackgroundMakesItTransparent() throws {
        let c = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 150, y: 50, width: 100, height: 100))
        let px = pixels(try render({ $0.background = .remove }, mask: c.makeImage()!))
        #expect(px[3] == 0)
        #expect(px[(100 * 400 + 200) * 4 + 3] == 255)
    }
    @Test func savedCopyLandsInLuminaAsItsOwnPhoto() async throws {
        let dir = URL.temporaryDirectory.appending(path: "edits-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CaptureStore(directory: dir)
        let jpg = try store.add(image: PhotoEditRenderer.encode(source, transparent: false))
        let png = try store.add(image: PhotoEditRenderer.encode(source, transparent: true))
        #expect(Set(try await store.assets().map(\.id)) == [jpg, png])
        #expect(try store.exportFile(for: png).pathExtension == "png")
        try store.delete(ids: [jpg, png])
        #expect(try await store.assets().isEmpty)
    }
}
